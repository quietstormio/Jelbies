//
//  DecorModel.swift
//  Interactive decor (store, part B): the kinds, their floor footprints, where one may be put, and the live field the room and the Jellies share.
//
//  Kinds: beanbag (2 spots, big, a Jelly sinks into it), floor cushion (sit), potted plant (boop, leaves wiggle), ball (kick it, it rolls), small rug
//  (items sit on it), toy box (peek in), night light (glows at night), bouncy mat (2 spots, big, hop on it). Room capacity is `StoreTuning.roomCapacity`
//  spots; a big item takes 2.
//
//  OBSTACLES. Solid decor is a walking obstacle in `RoomLayout.resolve` (so wander, run goals, come-here, dining approach and the race-return spots all
//  go round it through the one floor resolver), and EVERY decor item (solid or flat) is kept clear of by sleep spots (`sleepFloorOK`). Flat decor
//  (rug, bouncy mat) and the ball are walked over. A Jelly that is about to use a piece (sit in the beanbag, hop on the mat) is exempt from that one
//  piece only (`BlobBrain.decorIgnore`).
//
//  PLACEMENT. Items go anywhere visible on the floor except: on the sofa / table / the room plant, over another item, and (solid items only) inside the
//  CORE (the middle of the rug and the front strip: the meal tray, the come-here spot, the bowls, the sleeping pile and the group row live there).
//  A small item may sit fully ON the rug; a big one may not straddle its edge.
//

import simd
import Foundation

nonisolated enum DecorKind: String, CaseIterable, Codable, Sendable {
    case beanbag, cushion, plant, ball, rug, toybox, nightlight, bouncymat
    // the second batch (2026-10-20): furniture ...
    case loveseat, petbed, pouf, rockingchair, armchair, swing, diningset, bookshelf, wardrobe, divider, floorlamp, slide, monstera
    // ... and toys
    case duck, blocks, spintop, toycar, yarnball, drum
    // soccer (2026-10-20, replaces the football): the ball is kicked with a stomp step, dribbled and passed; the goal is shot at (Room/DecorField+Soccer.swift)
    case soccerball, minigoal
    // batch 3 (2026-10-24, Room/DecorKind+Batch3.swift): more furniture and toys
    case roundtable, cushionpile, aquarium, plantstand, easel, mirror, clock
    case bubblemachine, rockinghorse, jackinbox, plushbear, toypiano, pinwheel
    // batch 4 (2026-10-27, Room/DecorKind+Batch4.swift): more toys
    case beachball, playtunnel, ringstacker, toyrocket, plushdino, kickscooter
    // Park-only (2026-10-25, Park/ParkToys.swift): never sold; placed permanently in the Park
    case seesaw, sandbox, hopscotch
    // batch 5 (2026-11-04, Room/DecorKind+Batch5.swift): sport toys
    case footbag, frisbee, skateboard, hoop

    /// The first eight pieces (circle placement geometry, as they were built).
    static let original: [DecorKind] = [.beanbag, .cushion, .plant, .ball, .rug, .toybox, .nightlight, .bouncymat]
    static let batch2: [DecorKind] = DecorKind.allCases.filter { !original.contains($0) }
    /// Which tab of the Shop / Bag lists it.
    enum Category: String, Sendable { case furniture, toys }
    /// A piece that is only ever out during Play (the soccer net, owned from the Shop): it cannot be put in the room.
    var isPlayOnly: Bool { self == .minigoal }
    var category: Category {
        switch self {
        case .seesaw, .sandbox, .hopscotch, .ball, .bouncymat, .duck, .blocks, .spintop, .toycar, .yarnball, .drum, .soccerball, .minigoal: return .toys
        default: return Self.batch3Toys.contains(self) || Self.batch4Toys.contains(self) || Self.batch5Toys.contains(self) ? .toys : .furniture
        }
    }
    /// Pieces that roll when kicked (the ball and its cousins).
    var rolls: Bool { self == .ball || self == .yarnball || self == .toycar || self == .soccerball || self == .beachball || self == .footbag || self == .frisbee || self == .skateboard }
    /// Round things a pair of Jellies may pass to each other.
    var isBallLike: Bool { self == .ball || self == .yarnball || self == .soccerball || self == .beachball || self == .footbag || self == .frisbee }
    /// Radius of the rolling piece for the wall bounce and the roll angle.
    var rollRadius: Float {
        switch self {
        case .ball: return 0.27; case .yarnball: return 0.30; case .soccerball: return SoccerTuning.radius; case .toycar: return 0.42; case .skateboard: return 0.42; case .footbag: return 0.17; case .frisbee: return 0.16; case .beachball: return 0.34
        default: return 0.27
        }
    }

    var storeID: String { "decor-" + rawValue }
    init?(storeID id: String) {
        guard id.hasPrefix("decor-"), let k = DecorKind(rawValue: String(id.dropFirst(6))) else { return nil }
        self = k
    }
    /// The seating and sleeping pieces were authored for Jellies at about 0.8 scale: in game they are drawn, measured and used 1.25x (art, footprint, sit points, pivots, slide path, sleep point).
    static let bigScale: Float = 1.25
    var scale: Float {
        switch self {
        case .loveseat, .swing, .rockingchair, .armchair, .pouf, .diningset, .petbed, .slide: return Self.bigScale
        case .seesaw: return 1.4          // (Park toys are drawn and measured bigger so they read next to the Jelbies)
        case .sandbox: return 1.15
        default: return 1
        }
    }
    /// Width scale: the loveseat's art is 1.4x wide (1.25x in depth and height) so two bodies of ~1.3 sit side by side between its arms.
    var scaleX: Float { self == .loveseat ? 1.4 : scale }
    var spec: DecorSpec {
        var s = baseSpec
        let k = scale
        if k != 1 {
            let h0 = s.half
            s.half *= k; s.height *= k; s.corner *= k
            s.half.x = h0.x * scaleX
            // The room has no space for a swing 2.4 deep (between the sofa and the meal core there is ~1.9) or a slide 2.0 wide in portrait: their frames keep the
            // authored depth / width as walking footprints (the art is 1.25x; only the footprint of the legs / rails stays), everything else scales whole.
            if self == .swing { s.half.y = h0.y }
            if self == .slide { s.half.x = h0.x }
            if self == .swing || self == .slide || self == .petbed { s.units = 3 }          // 1.25x: the swing, the slide and the pet bed take 3 room spots
        }
        return s
    }
    /// The footprints as authored (JSON `footprint_half`, before `scale`).
    private var baseSpec: DecorSpec {
        switch self {
        case .beanbag: return DecorSpec(half: SIMD2(0.72, 0.72), height: 0.73, solid: true, units: 2, corner: 0.72, reach: 1)
        case .cushion: return DecorSpec(half: SIMD2(0.37, 0.37), height: 0.24, solid: true, units: 1, corner: 0.2, reach: 0.55)
        case .plant: return DecorSpec(half: SIMD2(0.30, 0.31), height: 1.05, solid: true, units: 1, corner: 0.30, reach: 1)
        case .ball: return DecorSpec(half: SIMD2(0.27, 0.27), height: 0.54, solid: false, units: 1, corner: 0.27, reach: 1)
        case .rug: return DecorSpec(half: SIMD2(0.95, 0.67), height: 0.06, solid: false, units: 1, corner: 0.15, reach: 1)
        case .toybox: return DecorSpec(half: SIMD2(0.52, 0.41), height: 0.62, solid: true, units: 1, corner: 0.08, reach: 1)
        case .nightlight: return DecorSpec(half: SIMD2(0.26, 0.26), height: 0.68, solid: true, units: 1, corner: 0.20, reach: 1)
        case .bouncymat: return DecorSpec(half: SIMD2(0.88, 0.88), height: 0.14, solid: false, units: 2, corner: 0.2, reach: 1)
        // second batch: footprints are the JSON `footprint_half` / `spots` / `solid` (the sub-mesh bounds may stick out: leaves, an open door, the yarn strand)
        case .loveseat: return DecorSpec(half: SIMD2(1.35, 0.55), height: 1.06, solid: true, units: 2, corner: 0.2, reach: 1, box: true)
        case .petbed: return DecorSpec(half: SIMD2(1.07, 1.07), height: 0.58, solid: true, units: 2, corner: 1.07, reach: 1, box: true)
        case .pouf: return DecorSpec(half: SIMD2(0.6, 0.6), height: 0.48, solid: true, units: 1, corner: 0.6, reach: 1, box: true)
        case .rockingchair: return DecorSpec(half: SIMD2(0.68, 0.7), height: 1.28, solid: true, units: 1, corner: 0.2, reach: 1, box: true)
        case .armchair: return DecorSpec(half: SIMD2(0.88, 0.55), height: 1.305, solid: true, units: 1, corner: 0.2, reach: 1, box: true)
        case .swing: return DecorSpec(half: SIMD2(1.55, 0.95), height: 2.2, solid: true, units: 2, corner: 0.2, reach: 1, box: true)
        case .diningset: return DecorSpec(half: SIMD2(1.25, 0.62), height: 1.05, solid: true, units: 2, corner: 0.15, reach: 1, box: true)
        case .bookshelf: return DecorSpec(half: SIMD2(0.52, 0.24), height: 1.22, solid: true, units: 1, corner: 0.05, reach: 1, box: true)
        case .wardrobe: return DecorSpec(half: SIMD2(0.55, 0.3), height: 1.385, solid: true, units: 1, corner: 0.05, reach: 1, box: true)
        case .divider: return DecorSpec(half: SIMD2(0.9, 0.35), height: 1.55, solid: true, units: 1, corner: 0.05, reach: 1, box: true)
        case .floorlamp: return DecorSpec(half: SIMD2(0.29, 0.29), height: 1.515, solid: true, units: 1, corner: 0.29, reach: 1, box: true)
        case .slide: return DecorSpec(half: SIMD2(0.8, 1.4), height: 1.1, solid: true, units: 2, corner: 0.2, reach: 1, box: true)
        case .monstera: return DecorSpec(half: SIMD2(0.42, 0.42), height: 1.75, solid: true, units: 1, corner: 0.42, reach: 1, box: true)
        case .duck: return DecorSpec(half: SIMD2(0.34, 0.5), height: 0.9, solid: true, units: 1, corner: 0.3, reach: 1, box: true)
        case .blocks: return DecorSpec(half: SIMD2(0.26, 0.26), height: 1.5, solid: false, units: 1, corner: 0.26, reach: 1, box: true)
        case .spintop: return DecorSpec(half: SIMD2(0.34, 0.34), height: 0.82, solid: false, units: 1, corner: 0.34, reach: 1, box: true)
        case .toycar: return DecorSpec(half: SIMD2(0.38, 0.55), height: 0.69, solid: false, units: 1, corner: 0.2, reach: 1, box: true)
        case .yarnball: return DecorSpec(half: SIMD2(0.3, 0.3), height: 0.6, solid: false, units: 1, corner: 0.3, reach: 1, box: true)
        case .drum: return DecorSpec(half: SIMD2(0.42, 0.42), height: 0.55, solid: true, units: 1, corner: 0.42, reach: 1, box: true)
        case .soccerball: return DecorSpec(half: SIMD2(0.18, 0.18), height: 0.36, solid: false, units: 1, corner: 0.18, reach: 1, box: true)
        // the goal is a wall for walkers; the ball alone passes its mouth (DecorField+Soccer.swift handles its posts, side nets and back net)
        case .minigoal: return DecorSpec(half: SIMD2(0.8, 0.35), height: 0.9, solid: true, units: 2, corner: 0.05, reach: 1, box: true)
        default: return batch3Spec
        }
    }
    /// The footprint after `q` quarter turns (an odd count swaps the half extents).
    func spec(quarter q: Int) -> DecorSpec {
        var s = spec
        if q & 1 == 1 { s.half = SIMD2(s.half.y, s.half.x) }
        return s
    }
    /// What it does, in a sentence (shop and bag).
    var use: String {
        switch self {
        case .beanbag: return "A big squishy seat. Jelmiko sink into it. Love drains 15% slower while it is in the room."
        case .cushion: return "A soft cushion. Jelmiko sit on it."
        case .plant: return "Jelmiko sniff and boop it, and the leaves wiggle."
        case .ball: return "Jelmiko kick it and it rolls across the room."
        case .rug: return "A cosy little rug. Small things can sit on it."
        case .toybox: return "Jelmiko lean over to peek in at the toys."
        case .nightlight: return "A glowing mushroom for when the room goes dark."
        case .bouncymat: return "A big trampoline pad. Jelmiko bounce on it and it dips."
        case .loveseat: return "A two-seat sofa. Two friends hop up and cuddle."
        case .petbed: return "A cosy pet bed. A sleepy Jelmiko hops in and curls up."
        case .pouf: return "A round pouf. Jelmiko hop on and stand on it."
        case .rockingchair: return "Jelmiko sit in it and the chair rocks."
        case .armchair: return "A comfy armchair. Jelmiko hop up and sit."
        case .swing: return "A swing for two. Jelmiko stand on it and sway."
        case .diningset: return "A little table with two stools, one seat for each Jelmiko."
        case .bookshelf: return "Jelmiko lean in to look at the books."
        case .wardrobe: return "Jelmiko peek at the clothes inside; the door swings."
        case .divider: return "A painted screen. Jelmiko walk round it."
        case .floorlamp: return "A floor lamp that glows when the room goes dark."
        case .slide: return "Climb the steps and whoosh down the slide."
        case .monstera: return "A big leafy plant. Jelmiko boop it and the leaves wiggle."
        case .duck: return "A squeaky rubber duck. Boop it for a squeak."
        case .blocks: return "A stack of blocks. A kick sends them tumbling."
        case .spintop: return "Boop it and it spins, jiggles and falls over."
        case .toycar: return "A remote-control car. Kick it and it speeds along."
        case .yarnball: return "A ball of yarn. It rolls and trails its strand."
        case .drum: return "A drum. Boop it for a thump."
        case .soccerball: return "A soccer ball. Jelmiko kick it with their stubby legs, dribble it and pass it."
        case .minigoal: return "A goal for soccer. Comes out in Play."
        default: return batch3Use
        }
    }
    var title: String {
        switch self {
        case .beanbag: return "Beanbag"; case .cushion: return "Floor Cushion"; case .plant: return "Potted Plant"; case .ball: return "Bouncy Ball"
        case .rug: return "Small Rug"; case .toybox: return "Toy Box"; case .nightlight: return "Night Light"; case .bouncymat: return "Trampoline Pad"
        case .loveseat: return "Loveseat"; case .petbed: return "Pet Bed"; case .pouf: return "Pouf"; case .rockingchair: return "Rocking Chair"
        case .armchair: return "Armchair"; case .swing: return "Swing"; case .diningset: return "Dining Set"; case .bookshelf: return "Bookshelf"
        case .wardrobe: return "Wardrobe"; case .divider: return "Room Divider"; case .floorlamp: return "Floor Lamp"; case .slide: return "Slide"
        case .monstera: return "Monstera"; case .duck: return "Rubber Duck"; case .blocks: return "Block Stack"; case .spintop: return "Spinning Top"
        case .toycar: return "RC Car"; case .yarnball: return "Yarn Ball"; case .drum: return "Drum"
        case .soccerball: return "Soccer Ball"; case .minigoal: return "Soccer Net"
        default: return batch3Title
        }
    }
}

extension DecorKind {
    /// Where a sitter's base goes, piece-local (x, seat height, z), from the exports' `sit_points`; empty for a piece that is not hopped onto.
    var sitPoints: [SIMD3<Float>] { baseSitPoints.map { SIMD3($0.x * scaleX, $0.y * scale, $0.z * scale) } }
    private var baseSitPoints: [SIMD3<Float>] {
        switch self {
        case .beanbag: return [SIMD3(0, DecorModels.bagSeatY, DecorModels.bagSeatZ)]
        case .pouf: return [SIMD3(0, 0.47, 0)]          // (stood on: the cushion top is 0.60 world)
        case .armchair: return [SIMD3(0, 0.52, 0.3)]
        case .loveseat: return [SIMD3(-0.57, 0.52, 0.3), SIMD3(0.57, 0.52, 0.3)]          // (x 1.4x: seats 1.6 apart, two bodies of ~1.3 do not touch)
        case .diningset: return [SIMD3(-0.85, 0.47, 0), SIMD3(0.85, 0.47, 0)]
        case .rockingchair: return [SIMD3(0, 0.6, 0.2)]
        case .swing: return [SIMD3(-0.60, 0.6, 0), SIMD3(0.60, 0.6, 0)]          // (standing: the ropes hang at x +-1.2..1.4 world; two bodies of ~1.0 across clear them and each other)
        default: return batch3SitPoints
        }
    }
    /// The pet bed's lying point (piece-local): the base of a curled sleeper on the mattress.
    /// How far behind the slide's centre he stands to climb it (the JSON's approach point, scaled).
    static let slideApproach: Float = (1.28 * DecorKind.slide.scale) + 0.57
    static let sleepPoint = SIMD3<Float>(0, 0.12 * DecorKind.petbed.scale, 0.05)
    /// The seat faces this way (yaw about +y from +z); nil = the camera (every seat now: the sat-on pieces have a back that sets the way, the stood-on ones
    /// are faced front, also the stools (they used to face the table) and the horse / rocket (they used to be ridden side-on to the rock)).
    func seatFacing(_ seat: Int) -> Float? { nil }
    /// Sideways distance from the piece's centre to where a Jelly stands for it (the seat off to one side).
    var standOffsetX: Float { sitPoints.map { abs($0.x) }.max() ?? 0 }
    /// A piece a Jelly hops onto (a bottom-sit on its seat point, like the beanbag) as opposed to the cushion's plain sit.
    var hopSit: Bool { !sitPoints.isEmpty }
    /// The piece has a real backrest behind its seat point (the beanbag's raised crest counts: it is a back he leans into). Only these are SAT on.
    var hasBackrest: Bool {
        switch self {
        case .beanbag, .armchair, .loveseat, .rockingchair: return true
        default: return false
        }
    }
    /// A hop-sit piece with no backrest (pouf, stools, swing, cushion pile, rocking horse, rocket, seesaw, spring bunny, sandbox): he hops up as usual but STANDS on it, upright,
    /// both feet planted on the seat inside its footprint, a small knee-bob and arms out for balance, riding the seat's motion a little less than a sitter. One rule for
    /// every Jelbie (the player's, the park visitors) and every new piece: a new `sitPoints` piece without a back stands without any other change.
    var standsOn: Bool { hopSit && !hasBackrest && self != .seesaw }          // (the Park seesaw is SAT on, on its cushions: Park/SeesawRide.swift)
    /// The pieces whose Jelly behaviour is wired (the rest are scenery that is walked round).
    static let wired: Set<DecorKind> = Set(DecorKind.allCases)
    /// What a Jelly may actually pick with it right now (`interaction` for a wired piece).
    var activeInteraction: IdleKind? { Self.wired.contains(self) ? interaction : nil }
    /// Does a Jelly's `move` apply to this piece?
    func offers(_ move: IdleKind) -> Bool { activeInteraction == move }
    /// The interaction a Jelly may pick with it (nil = none).
    var interaction: IdleKind? {
        switch self {
        case .beanbag, .cushion, .pouf, .armchair, .loveseat, .diningset, .rockingchair, .swing: return .decorSit
        case .plant, .monstera, .duck, .drum, .spintop: return .decorBoop
        case .ball, .blocks, .toycar, .yarnball: return .decorKick
        case .toybox, .bookshelf, .wardrobe: return .decorPeek
        case .bouncymat: return .decorHop
        case .slide: return .decorSlide
        case .soccerball: return .soccerKick
        case .seesaw, .sandbox: return .decorSit
        case .hopscotch: return .decorHopscotch
        case .minigoal: return .decorBoop          // (alone it is walked up to and booped; with a soccer ball in the room it is shot at through the ball's own behaviour and is not offered, see `DecorField.available`)
        case .petbed, .rug, .nightlight, .divider, .floorlamp: return nil
        default: return batch3Interaction
        }
    }
}

nonisolated struct DecorSpec: Sendable {
    /// Floor footprint half extents (x, z).
    var half: SIMD2<Float>
    var height: Float
    /// Blocks walking (flat things and the ball are walked over).
    var solid: Bool
    /// Room spots it takes (a big piece 2).
    var units: Int
    /// Corner radius of the footprint (= half.x for a round one).
    var corner: Float
    /// Fraction of a Jelly's footprint radius that has to keep off it (a low cushion: his round belly goes over it).
    var reach: Float
    /// Placement geometry: the first eight pieces are circles round `radius` (as built); the second batch uses its rounded box (a loveseat is 2.7 wide but only 1.1 deep).
    var box = false
    /// The circle round the footprint.
    var radius: Float { max(half.x, half.y) }
    /// The rounded box placement tests use: inner half extents and the rounding radius (a circle = no inner box, the whole radius).
    var inner: SIMD2<Float> { box ? simd_max(half - SIMD2(repeating: min(corner, min(half.x, half.y))), .zero) : .zero }
    var round: Float { box ? min(corner, min(half.x, half.y)) : radius }
    var big: Bool { units >= 2 }
    var flat: Bool { height < 0.2 && !solid }
}

/// One piece of decor in the room, as it is saved.
nonisolated struct PlacedDecor: Codable, Equatable, Sendable {
    var uid: Int
    var kind: DecorKind
    var x: Float
    var z: Float
    /// Quarter turns about the vertical (0...3; nil = 0 so old saves decode).
    var turns: Int?
    var quarter: Int { (turns ?? 0) & 3 }
    var at: SIMD2<Float> { SIMD2(x, z) }
}

/// A piece as the walk resolver and the Jellies see it.
struct DecorFoot: Equatable, Sendable {
    var uid: Int
    var kind: DecorKind
    var centre: SIMD2<Float>
    /// Height it is lifted (sitting on the rug).
    var lift: Float = 0
    /// Quarter turns (see `PlacedDecor.turns`).
    var quarter = 0
    var yaw: Float { Float(quarter) * .pi / 2 }
    /// play-net-r1: the temporary play net is the mini goal drawn and measured 1.6 times its size (a per-piece scale; nothing is saved).
    var scale: Float { uid == PlayNetTuning.uid ? PlayNetTuning.scale : 1 }
    var spec: DecorSpec {
        var s = kind.spec(quarter: quarter)
        if scale != 1 { s.half *= scale; s.height *= scale; s.corner *= scale }
        return s
    }
    /// A piece-local offset (x, z) in the world, and a world offset in the piece's frame.
    func turned(_ v: SIMD2<Float>) -> SIMD2<Float> { DecorPlacement.turn(v, quarter) }
    func local(_ v: SIMD2<Float>) -> SIMD2<Float> { DecorPlacement.turn(v, (4 - quarter) & 3) }
    var radius: Float { spec.radius }
    var box: RoomLayout.FlatBox {
        let sp = spec          // (once: `box` is read every step by every body's footprint tests)
        var c = centre, h = sp.half
        // park-hopscotch-r1: while a game is on the wall runs out west to the floor's edge (the strip beside the court is narrower than a body: a dead end)
        // (hopscotch-fix-r2: only where that strip really is too narrow for a body, the portrait floor; the landscape floor leaves 0.4 m for a body's centre between the wall and the floor's edge, so the strip stays open: sealing it shut left the floor corner south of the court a pocket with no way out)
        if kind == .hopscotch, quarter == 0, HopscotchTuning.walled, Self.westStripTooNarrow(centre: c, half: h) { c.x -= HopscotchTuning.westExtend / 2; h.x += HopscotchTuning.westExtend / 2 }
        return .init(centre: c, half: h, height: sp.height + lift, radius: min(sp.corner, min(sp.half.x, sp.half.y)))
    }
    /// The room between the court's wall (one body radius, 0.56, beyond the west edge) and the roam floor's left edge, over the court's length, is less than `HopscotchTuning.westStripMin`.
    private static func westStripTooNarrow(centre c: SIMD2<Float>, half h: SIMD2<Float>) -> Bool {
        guard let rf = GameCamera.roamFloor else { return true }
        let hw = min(rf.halfWidth(at: c.y - h.y), rf.halfWidth(at: c.y + h.y))
        return hw - (-(c.x - h.x) + 0.7 * HopscotchTuning.wallReach) < HopscotchTuning.westStripMin
    }
    /// Distance from `p` to the edge of the footprint (negative inside).
    func distance(_ p: SIMD2<Float>) -> Float { RoomLayout.boxDistanceXZ(p, box) }
}

enum DecorTuning {
    /// A plausible 10-spot room (an aquarium, the mat, a toy box, a plant, a night light, a bookshelf, a wardrobe, a ball, a monstera): the capture aid and the tests fill the room with it.
    static let fullRoom: [DecorKind] = [.aquarium, .bouncymat, .toybox, .plant, .nightlight, .bookshelf, .wardrobe, .ball]
    /// The second batch, big furniture (10 spots; fits a portrait room): swing, loveseat, slide, rocking chair, bookshelf, floor lamp, duck.
    static let furnitureRoom: [DecorKind] = [.slide, .aquarium, .bookshelf, .wardrobe, .divider, .monstera, .floorlamp]
    /// The pet bed, the dining set and small pieces (10 spots).
    static let bedRoom: [DecorKind] = [.petbed, .aquarium, .bookshelf, .roundtable, .easel]
    /// The heaviest new meshes (triangles), 10 spots: the perf test's room. (2026-11-15: the yarn ball rolls where the toy car did; the toy car is retired,
    /// and a retired piece can be neither granted nor placed.)
    static let heaviestRoom: [DecorKind] = [.slide, .aquarium, .minigoal, .bookshelf, .yarnball]
}

// MARK: - where things may go

enum DecorPlacement {
    /// A small front-centre box (the bowls at x +-0.9 z 1.9, the tray at x +-0.5 z 1.7..2.2, the come-here spot (0, 2.4)): solid decor stays out, from there to the front of the
    /// floor (z 14). The rest of the floor is free.
    static let coreMin = SIMD2<Float>(-1.25, 1.55), coreMax = SIMD2<Float>(1.25, 14)
    static let minZ: Float = -4.3, maxZ: Float = 3.0
    /// The front of the visible floor above the bottom HUD buttons (a piece's front edge may reach it): from the camera at this fraction of the screen height, never less than 3.0.
    static var frontZ: Float {
        let a = GameCamera.aspect, size = CGSize(width: CGFloat(1000 * a), height: 1000)
        let z = GameCamera.floorPoint(screen: CGPoint(x: size.width / 2, y: 880), size: size)?.y ?? maxZ
        return min(max(z, maxZ), 12)
    }
    /// Gap kept between two items and between an item and the sofa / table.
    static let gap: Float = 0.06

    /// Half of the visible floor width at depth `z` (the camera sees less of the floor near the front).
    static func visibleHalf(z: Float) -> Float { GameCamera.visibleHalfWidthAtBody(z: z) * 0.93 }
    /// The most |x| a piece may have at depth `z`: on screen, and (when a Jelly plays with it) where a Jelly's centre can go: he has to be
    /// able to stand at it (at its seat, for a seat off to one side).
    static func xLimit(_ kind: DecorKind, z: Float, quarter q: Int = 0) -> Float {
        let s = kind.spec(quarter: q), off = q & 1 == 0 ? kind.standOffsetX : (kind.hopSit ? BlobBrain.bagHopGap + 0.1 : 0)          // (turned a quarter, the hop-up spot lies to the side of the seat)
        let seen = visibleHalf(z: z) - (s.box ? s.half.x : s.radius)
        guard kind.interaction != nil || kind == .petbed || kind == .minigoal else { return laneWidened(kind, z: z, limit: seen, quarter: q) }
        return laneWidened(kind, z: z, limit: min(seen, GameCamera.visibleHalfWidthAtBody(z: z) * GameCamera.screenFill - max(GameCamera.bodyHalfExtent, 0.63) - off))
    }
    /// A wide solid piece (the slide, the goal) has to clear the core (|x| >= 2) with its whole footprint, so on a portrait screen the lane between the core and the
    /// screen edge was a sliver (~0.2 wide) and a finger could only ever land in one side's: the piece stuck on the left of the screen (2026-10-23). Such a piece may
    /// lean past the screen edge (its centre stays on screen, inside the walls) so the lane is at least `minLane` wide.
    static let minLane: Float = 0.45
    static func laneWidened(_ kind: DecorKind, z: Float, limit: Float, quarter q: Int = 0) -> Float {
        let s = kind.spec(quarter: q)
        guard s.solid, s.box else { return limit }
        let need = coreMax.x + s.inner.x + s.round + minLane
        let cap = min(GameCamera.visibleHalfWidthAtBody(z: z) * 0.97, RoomLayout.maxX - 0.02 - s.half.x)
        return max(limit, min(need, cap))
    }

    /// A piece-local offset (x, z) turned `q` quarter turns (yaw about +y from +z).
    static func turn(_ v: SIMD2<Float>, _ q: Int) -> SIMD2<Float> {
        switch q & 3 { case 1: return SIMD2(v.y, -v.x); case 2: return -v; case 3: return SIMD2(-v.y, v.x); default: return v }
    }

    /// Core: the footprint's rounded box against the core rectangle (for a circle piece this is the old circle test).
    static func inCore(_ p: SIMD2<Float>, radius r: Float) -> Bool {
        let q = simd_max(simd_max(coreMin - p, p - coreMax), .zero)
        return simd_length(q) < r
    }
    static func inCore(_ kind: DecorKind, at p: SIMD2<Float>, quarter q: Int = 0) -> Bool {
        let s = kind.spec(quarter: q)
        let q = simd_max(simd_max(coreMin - (p + s.inner), (p - s.inner) - coreMax), .zero)
        return simd_length(q) < s.round
    }

    /// Two footprints (rounded boxes; a circle for the first eight pieces) closer than `gap`.
    static func overlaps(_ a: DecorKind, _ pa: SIMD2<Float>, _ b: DecorKind, _ pb: SIMD2<Float>, gap g: Float = DecorPlacement.gap, qa: Int = 0, qb: Int = 0) -> Bool {
        let sa = a.spec(quarter: qa), sb = b.spec(quarter: qb)
        let q = simd_max(simd_abs(pa - pb) - (sa.inner + sb.inner), .zero)
        return simd_length(q) < sa.round + sb.round + g
    }
    /// Clearance from the sofa for a footprint at `p` (negative = overlapping), sampled along its outline.
    static func sofaClearance(_ kind: DecorKind, at p: SIMD2<Float>, quarter q: Int = 0) -> Float {
        let s = kind.spec(quarter: q)
        guard s.box else { return RoomLayout.sofaDistanceXZ(p) - s.radius }
        var d = RoomLayout.sofaDistanceXZ(p)
        for o in outline(kind, at: p, quarter: q) { d = min(d, RoomLayout.sofaDistanceXZ(o)) }
        return d
    }
    /// Points round the footprint's rounded outline (every ~0.2).
    static func outline(_ kind: DecorKind, at p: SIMD2<Float>, quarter q: Int = 0) -> [SIMD2<Float>] {
        let s = kind.spec(quarter: q), r = s.round, i = s.inner
        var out: [SIMD2<Float>] = []
        let nx = max(1, Int((2 * i.x / 0.2).rounded(.up))), nz = max(1, Int((2 * i.y / 0.2).rounded(.up)))
        for k in 0...nx { let x = -i.x + 2 * i.x * Float(k) / Float(nx); out.append(p + SIMD2(x, -i.y - r)); out.append(p + SIMD2(x, i.y + r)) }
        for k in 0...nz { let z = -i.y + 2 * i.y * Float(k) / Float(nz); out.append(p + SIMD2(-i.x - r, z)); out.append(p + SIMD2(i.x + r, z)) }
        for (cx, cz) in [(Float(-1), Float(-1)), (1, -1), (-1, 1), (1, 1)] {
            for a in stride(from: Float(0.2), to: Float.pi / 2 - 0.1, by: 0.45) {
                out.append(p + SIMD2(cx * (i.x + r * cosf(a)), cz * (i.y + r * sinf(a))))
            }
        }
        return out
    }

    /// Lift (on the rug) of an item at `p`, or nil when it overlaps the rug's edge or the rug cannot host it.
    static func rugLift(_ kind: DecorKind, at p: SIMD2<Float>, others: [PlacedDecor], ignoring: Int?) -> Float {
        for o in others where o.uid != ignoring && o.kind == .rug && kind != .rug {
            if !kind.spec.big, simd_distance(p, o.at) + kind.spec.radius <= o.kind.spec.radius - 0.02 { return o.kind.spec.height }
        }
        return 0
    }

    static func isValid(_ kind: DecorKind, at p: SIMD2<Float>, among others: [PlacedDecor], ignoring uid: Int? = nil, quarter q: Int = 0) -> Bool {
        let s = kind.spec(quarter: q)
        let walked = kind.interaction != nil || kind == .petbed || kind == .minigoal          // (a Jelly walks to it: the pet bed too; the goal is shot at from in front)
        // A big deep piece (swing, slide, pet bed at 1.25x) may stand far back: it is its FRONT (where a Jelly stands for it, or the slide's climb behind it) that has to be on walkable floor
        let deep = s.box && s.half.y > 0.9
        let lowZ = walked ? (deep ? minZ : max(minZ, GameCamera.walkMinZ)) : minZ, highZ = frontZ - (s.box ? s.half.y : s.radius)          // (the piece's front edge may reach the front of the visible floor; a Jelly's stand spot is clamped onto walkable floor)
        guard p.y >= lowZ, p.y <= highZ, abs(p.x) <= xLimit(kind, z: p.y, quarter: q) else { return false }
        // inside the walls (the room is 10 wide; a landscape screen sees past them)
        guard abs(p.x) + (s.box ? s.half.x : s.radius) <= RoomLayout.maxX - 0.02 else { return false }
        // the slide is climbed from behind: that spot (1.85 back) has to be floor a Jelly can stand on
        if deep, walked, kind != .slide, p.y + s.half.y + 0.9 < GameCamera.walkMinZ { return false }
        if kind == .slide {
            let ap = p + turn(SIMD2(0, -DecorKind.slideApproach), q)          // (where a Jelly stands to climb it)
            // (the same bounds the stand spot is clamped to in `BlobBrain.decorStand`, so a placement the player is allowed never leaves the slide without a climb spot)
            // the rider comes off the chute's end (turned with the piece) and walks on: a body's radius plus a margin beyond it has to be walkable floor too, else he lands off the floor and is dragged out through the slide
            let lp = p + turn(SIMD2(0, BlobBrain.slideAt(BlobBrain.slideLength).z + 0.55 + 0.15), q)
            if lp.y > min(GameCamera.walkMaxZ, GameCamera.roamRect.max.y, GameCamera.roamMaxZ) || lp.y < GameCamera.walkMinZ { return false }
            if ap.y < GameCamera.walkMinZ + 0.1 || ap.y > min(GameCamera.walkMaxZ, GameCamera.roamRect.max.y) - 0.15 || abs(ap.x) > GameCamera.roamRectWide.max.x - 0.2 || abs(ap.x) > max(0, GameCamera.visibleHalfWidthAtBody(z: ap.y) * 0.93 - 0.2) { return false }
        }
        guard sofaClearance(kind, at: p, quarter: q) > gap else { return false }
        for c in RoomLayout.cylinders {
            let b = RoomLayout.FlatBox(centre: p, half: s.half, height: 1, radius: s.round)
            if RoomLayout.boxDistanceXZ(c.centre, b) < c.radius + gap { return false }
        }
        for o in others where o.uid != uid {
            let orad = o.kind.spec.radius, d = simd_distance(p, o.at)
            if !overlaps(kind, p, o.kind, o.at, qa: q, qb: o.quarter) { continue }
            // the rug hosts small things that sit fully on it
            if o.kind == .rug, kind != .rug, !s.big, d + s.radius <= orad - 0.02 { continue }
            if kind == .rug, o.kind != .rug, !o.kind.spec.big, d + orad <= s.radius - 0.02 { continue }
            return false
        }
        return true
    }

    /// The free spot a new item goes to: a grid over the floor, nearest to the item's liking (solid pieces at the sides, balanced left and right;
    /// flat ones nearer the middle), deterministic. nil = nowhere to put it.
    static func findSpot(_ kind: DecorKind, among placed: [PlacedDecor]) -> SIMD2<Float>? {
        let s = kind.spec
        let left = placed.filter { $0.x < 0 }.count, right = placed.count - left
        let sideSign: Float = left <= right ? -1 : 1
        var best: (SIMD2<Float>, Float)?
        var z = minZ
        while z <= maxZ + 1e-4 {
            var x: Float = -5
            while x <= 5.0001 {
                let p = SIMD2<Float>(x, z)
                if isValid(kind, at: p, among: placed) {
                    // the sides first (left and right in turn), then the back, the middle of the floor last (flat pieces may go there, solid ones may not)
                    var cost = abs(z - 0.4) * 0.25 + (sideSign * x > 0 ? 0 : 3) + (3.6 - abs(x)) * 0.5 + max(0, 3.0 - simd_length(p)) * 0.3
                    if inCore(kind, at: p) { cost += 6 }
                    // (toy-audit-r1: a toy keeps clear of the other toys: within 1.5 of one it costs more, so a drum does not end up right behind the hoop while there is free floor elsewhere)
                    if kind.category == .toys { for o in placed where o.kind.category == .toys && simd_distance(p, o.at) - kind.spec.radius - o.kind.spec.radius < 1.5 { cost += 5 } }
                    if best == nil || cost < best!.1 - 1e-5 { best = (p, cost) }
                }
                x += 0.1
            }
            z += 0.1
        }
        return best?.0
    }

    /// The feet the room and the Jellies see for a list of placed pieces (items fully on the rug are lifted).
    static func feet(_ placed: [PlacedDecor]) -> [DecorFoot] {
        placed.map { p in DecorFoot(uid: p.uid, kind: p.kind, centre: p.at, lift: p.uid == PlayNetTuning.uid ? 0 : rugLift(p.kind, at: p.at, others: placed, ignoring: p.uid), quarter: p.quarter) }
    }
    /// Saved rooms: any slide that fails the placement rules (e.g. its landing is off the walkable floor) moves to the nearest valid spot, searching outward. Only slides are touched.
    /// Returns the fixed list, nil when nothing changed.
    static func refitSlides(_ list: [PlacedDecor]) -> [PlacedDecor]? {
        var out = list, changed = false
        for i in out.indices where out[i].kind == .slide {
            let s = out[i]
            if isValid(.slide, at: s.at, among: out, ignoring: s.uid, quarter: s.quarter) { continue }
            var best: (SIMD2<Float>, Float)?
            for a in -80...80 { for b in -80...80 {
                let c = s.at + SIMD2(Float(a), Float(b)) * 0.1, d = simd_length(c - s.at)
                if best.map({ d >= $0.1 }) ?? false { continue }
                if isValid(.slide, at: c, among: out, ignoring: s.uid, quarter: s.quarter) { best = (c, d) }
            } }
            if let b = best?.0 { out[i].x = b.x; out[i].z = b.y; changed = true }
        }
        return changed ? out : nil
    }
    /// The spot nearest `p` (within 1.5) where the piece fits after a turn to `q` quarters, nil when none does.
    static func spotAfterTurn(_ kind: DecorKind, at p: SIMD2<Float>, quarter q: Int, among others: [PlacedDecor], ignoring uid: Int) -> SIMD2<Float>? {
        if isValid(kind, at: p, among: others, ignoring: uid, quarter: q) { return p }
        var best: (SIMD2<Float>, Float)?
        for i in -15...15 { for j in -15...15 {
            let c = p + SIMD2(Float(i), Float(j)) * 0.1, d = simd_length(c - p)
            if d > 1.5 || (best.map { d >= $0.1 } ?? false) { continue }
            if isValid(kind, at: c, among: others, ignoring: uid, quarter: q) { best = (c, d) }
        } }
        return best?.0
    }
}

// MARK: - the live field

/// What is animating on one piece.
struct DecorAnim: Equatable, Sendable {
    /// Sat in (beanbag, cushion): 0...1, eased toward `sinkWant` (the sitter sets it each step).
    var sink: Float = 0
    var sinkWant: Float = 0
    /// A boop or a landing: a decaying kick (leaves wiggle, the mat dips, the toys jump).
    var kick: Float = 0
    var kickT: Float = 0
    /// Toy box: peeked into.
    var peek: Float = 0
    var peekWant: Float = 0
    /// Ball: floor position, velocity and orientation.
    var pos = SIMD2<Float>.zero
    var vel = SIMD2<Float>.zero
    var rot = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
    var moving: Bool { simd_length_squared(vel) > 1e-4 }
    // --- the second batch ---
    /// A seat each (loveseat cushions, stools, swing seats): pressed in while somebody sits on it.
    var seatSink = SIMD2<Float>.zero
    var seatWant = SIMD2<Float>.zero
    /// Rocking chair / swing: how hard it is rocking (0...1, eased to `rockWant`), and its clock.
    var rockAmp: Float = 0
    var rockWant: Float = 0
    var rockT: Float = 0
    /// Spinning top: angular speed, its turned angle, and the fall (0 = up; 0...1.6 = tipping over, lying, righting).
    var spin: Float = 0
    var spinAngle: Float = 0
    var fallT: Float = -1
    var fallAxis: Float = 0
    /// Toy car: heading (yaw so that its nose points along its travel) and the wheels' turn. Yarn ball: where its strand trails.
    var heading: Float = 0
    var wheel: Float = 0
    /// Kick scooter: it is being ridden (its position is `pos`, not the parked spot) and how far its bars are steered (rad).
    var carried = false
    var steer: Float = 0
    /// The block tower: nil = stacked. Time since it was knocked over.
    var blocks: [TumbleBlock] = []
    var tumbleT: Float = -1
    /// toy-sweep-r1: the tower coming back (-1 = not yet): 0...0.5 the lying blocks shrink where they lie, 0.5...1 the stack grows at its home spot. Only when no Jelmiko is near the spot.
    var restackT: Float = -1
    /// toy-sweep-r1: someone stepped to the spot while the stack was growing: it shrinks away again (then waits for a clear spot once more).
    var restackBack = false
    /// The blocks are drawn in the world's frame (a tumble: no quarter turn is put on them afterwards); the growing stack is drawn as the piece itself.
    var blocksWorld: Bool { tumbleT >= 0 && restackT < 0.5 }
    /// Soccer ball: who kicked it last (steer id, -1 none) and seconds since; the kicker is not bumped by his own ball as it leaves his toe.
    var kicker = -1
    var kickAge: Float = 99
    /// Soccer ball: inside a goal's mouth (its uid; -1 none): a crossing scores once, until it has rolled back out.
    var inGoal = -1
    var tumbling: Bool { tumbleT >= 0 }
    var active: Bool {
        sink > 0.002 || sinkWant > 0 || kick > 0.002 || peek > 0.002 || peekWant > 0 || moving || seatSink != .zero || seatWant != .zero
            || rockAmp > 0.002 || rockWant > 0 || spin > 0 || fallT >= 0 || tumbleT >= 0 || carried
    }
}

/// One block of the tumbling tower (position relative to the piece's origin).
struct TumbleBlock: Equatable, Sendable {
    var pos: SIMD3<Float>
    var vel: SIMD3<Float>
    var yaw: Float
    var yawV: Float
    var roll: Float
    var rollV: Float
    var rest = false
}

extension DecorField {
    /// Where tumbling block `i` is DRAWN (centre of its pivot, its turn and its size, about the piece's origin): the renderer and the audits read this one function.
    static func blockDrawn(_ a: DecorAnim, _ i: Int, pivot pv: SIMD3<Float>) -> (c: SIMD3<Float>, q: simd_quatf, s: Float) {
        if a.restackT >= 0.5 { return (pv, simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)), smooth(0, 1, 2 * (a.restackT - 0.5))) }          // the stack growing at home
        let blk = a.blocks[i]
        let q = simd_quatf(angle: blk.yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: blk.roll, axis: SIMD3(1, 0, 0))
        return (blk.pos, q, a.restackT >= 0 ? smooth(0, 1, 1 - 2 * a.restackT) : 1)
    }
    /// The bounding radius of each block about its pivot (the sphere that holds it however it turns).
    static let blockRadii: [Float] = {
        guard let art = DecorMeshes.loaded[.blocks] else { return [0.34, 0.32, 0.30, 0.28, 0.26] }
        return art.parts.map { p in p.positions.map { simd_length($0 - p.pivot) }.max() ?? 0.3 }
    }()
    /// Each block's box about its pivot: where its centre sits relative to the pivot, and its half extents.
    static let blockShapes: [(off: SIMD3<Float>, h: SIMD3<Float>)] = {
        guard let art = DecorMeshes.loaded[.blocks] else { return (0..<5).map { _ in (SIMD3<Float>.zero, SIMD3<Float>(0.25, 0.17, 0.25)) } }
        return art.parts.map { p in
            var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
            for v in p.positions { lo = simd_min(lo, v); hi = simd_max(hi, v) }
            return ((lo + hi) * 0.5 - p.pivot, (hi - lo) * 0.5)
        }
    }()
    /// Do two tumbling blocks' boxes overlap (separating-axis test over their real turns)? The axis (from `a` toward `b`) and the depth along it to push them apart.
    static func blockOverlap(_ a: TumbleBlock, _ i: Int, _ b: TumbleBlock, _ j: Int) -> (n: SIMD3<Float>, pen: Float)? {
        let sa = blockShapes[min(i, blockShapes.count - 1)], sb = blockShapes[min(j, blockShapes.count - 1)]
        func frame(_ k: TumbleBlock) -> simd_quatf { simd_quatf(angle: k.yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: k.roll, axis: SIMD3(1, 0, 0)) }
        let qa = frame(a), qb = frame(b)
        let axa = [qa.act(SIMD3(1, 0, 0)), qa.act(SIMD3(0, 1, 0)), qa.act(SIMD3(0, 0, 1))], axb = [qb.act(SIMD3(1, 0, 0)), qb.act(SIMD3(0, 1, 0)), qb.act(SIMD3(0, 0, 1))]
        let d = (b.pos + qb.act(sb.off)) - (a.pos + qa.act(sa.off))
        var axes = axa + axb
        for x in 0..<3 { for y in 0..<3 { let c = simd_cross(axa[x], axb[y]); if simd_length(c) > 1e-3 { axes.append(simd_normalize(c)) } } }
        var bestSep = -Float.infinity, bestN = SIMD3<Float>(0, 1, 0)
        for ax in axes {
            let ra = abs(simd_dot(axa[0], ax)) * sa.h.x + abs(simd_dot(axa[1], ax)) * sa.h.y + abs(simd_dot(axa[2], ax)) * sa.h.z
            let rb = abs(simd_dot(axb[0], ax)) * sb.h.x + abs(simd_dot(axb[1], ax)) * sb.h.y + abs(simd_dot(axb[2], ax)) * sb.h.z
            let dd = simd_dot(d, ax), sep = abs(dd) - ra - rb
            if sep > bestSep { bestSep = sep; bestN = dd >= 0 ? ax : -ax }
        }
        return bestSep < 0.004 ? (bestN, 0.004 - bestSep) : nil          // (a hair of air: never touching on screen)
    }
    /// A Jelmiko's floor circle for the blocks (the walk's own contact reach).
    static let blockBodyR: Float = 0.45
    /// How long the blocks lie before the stack may come back, and how far clear of every Jelmiko the spot must be (beyond the body and the stack).
    static let restackWait: Float = 20, restackMargin: Float = 0.9
}

/// toy-sweep-r1: the puff where a toy was put away (floor point, its height, seconds since).
struct DecorPoof: Equatable, Sendable {
    static let life: Float = 0.7
    var at: SIMD2<Float>
    var height: Float
    var age: Float = 0
}

/// The room's decor as the sim reads it (main-thread, like `RoomLayout.dynamicBoxes`).
final class DecorField {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let shared = DecorField()

    private(set) var placed: [PlacedDecor] = []
    private(set) var feet: [DecorFoot] = []
    private(set) var anim: [Int: DecorAnim] = [:]
    /// toy-sweep-r1: the puffs of toys just put away (aged by `tickPoofs`; `DecorModels.build(poofs: true)` draws them).
    private(set) var poofs: [DecorPoof] = []
    func poof(at: SIMD2<Float>, height: Float) { poofs.append(DecorPoof(at: at, height: height)); version &+= 1 }
    func tickPoofs(dt: Float) {
        guard !poofs.isEmpty else { return }
        for i in poofs.indices { poofs[i].age += dt }
        poofs.removeAll { $0.age > DecorPoof.life }
    }
    /// Which Jelly (steer id) is using a piece.
    var occupant: [Int: Int] = [:]
    /// Seat by seat for the multi-seat pieces (loveseat, swing, dining stools): uid -> seat -> steer id. `occupant` also holds one of them.
    var seatOccupant: [Int: [Int: Int]] = [:]
    /// The pieces two Jelbies may use at once (`DecorKind.maxUsers`): uid -> the steer ids using it; the tunnel's direction of travel and how far through each user is (0...1).
    var coUsers: [Int: [Int]] = [:]
    var tunnelDir: [Int: Float] = [:]
    var progress: [Int: [Int: Float]] = [:]
    /// A Jelly may start using it: a single-seat piece nobody uses, or a multi-seat one with a seat free.
    func available(_ f: DecorFoot) -> Bool {
        guard f.uid != held else { return false }
        if f.kind == .minigoal, feet.contains(where: { $0.kind == .soccerball }) { return false }          // (with a ball the goal is shot at through the ball, never booped)
        if f.kind.sitPoints.count > 1 { return (seatOccupant[f.uid]?.count ?? 0) < f.kind.sitPoints.count }
        if f.kind.maxUsers > 1 {
            let n = coUsers[f.uid]?.count ?? 0
            if n >= f.kind.maxUsers { return false }
            // follow the leader: the next one goes in only when the one ahead is well on the way through
            if f.kind == .playtunnel, let pr = progress[f.uid], pr.values.contains(where: { $0 < 0.45 }) { return false }
            return true
        }
        return occupant[f.uid] == nil
    }
    /// One of the pieces several Jelbies use: he takes his place.
    func use(_ uid: Int, by id: Int) {
        guard let f = foot(uid), f.kind.maxUsers > 1 else { occupant[uid] = id; return }
        if !(coUsers[uid]?.contains(id) ?? false) { coUsers[uid, default: []].append(id) }
        occupant[uid] = coUsers[uid]?.first ?? id
    }
    /// The lowest free seat (or nil).
    func freeSeat(_ f: DecorFoot, preferring side: Float = 0) -> Int? {
        let n = max(f.kind.sitPoints.count, 1)
        let free = (0..<n).filter { seatOccupant[f.uid]?[$0] == nil }
        guard !free.isEmpty else { return nil }
        if n > 1, side != 0 { return free.min { abs(f.kind.sitPoints[$0].x - side) < abs(f.kind.sitPoints[$1].x - side) } }
        return free.first
    }
    func take(_ uid: Int, seat: Int, by id: Int) { seatOccupant[uid, default: [:]][seat] = id; occupant[uid] = id }
    func leave(_ uid: Int, by id: Int) {
        if var u = coUsers[uid] {
            u.removeAll { $0 == id }
            coUsers[uid] = u.isEmpty ? nil : u
            progress[uid]?[id] = nil
            if u.isEmpty { tunnelDir[uid] = nil; progress[uid] = nil }
            occupant[uid] = u.first
            return
        }
        if var s = seatOccupant[uid] {
            for (k, v) in s where v == id { s[k] = nil }
            seatOccupant[uid] = s.isEmpty ? nil : s
            if occupant[uid] == id { occupant[uid] = s.values.first }
        } else if occupant[uid] == id { occupant[uid] = nil }
    }
    /// World position of a seat (xz) and height of its surface right now.
    func seatWorld(_ uid: Int, seat: Int) -> SIMD3<Float>? {
        guard let f = foot(uid), !f.kind.sitPoints.isEmpty else { return nil }
        if f.kind == .seesaw { let p = SeesawTuning.seatLocal(seat: seat, theta: SeesawRide.shared.theta(uid)); let w = f.turned(SIMD2(p.x, p.z)); return SIMD3(f.centre.x + w.x, p.y + f.lift, f.centre.y + w.y) }          // (the seat on the turning plank)
        let p = DecorModels.seatPoint(f.kind, seat: seat, anim: anim[uid] ?? DecorAnim(), lift: f.lift)
        let w = f.turned(SIMD2(p.x, p.z))
        return SIMD3(f.centre.x + w.x, p.y, f.centre.y + w.y)
    }
    /// The piece the player has picked up in arrange mode: no Jelly starts using it meanwhile.
    var held: Int? { didSet { if let o = oldValue, held == nil { toyDropped(o) } } }
    /// What the room remembers about its toys (Room/DecorField+Toys.swift).
    var toys = ToyBook()
    /// Bumped when the pieces or their positions change; the mesh is rebuilt on it and while anything animates.
    private(set) var version = 0
    var animating: Bool { anim.values.contains { $0.active } }

    func set(_ list: [PlacedDecor]) {
        guard list != placed else { return }
        toyNoteChanges(list)
        let oldKinds = Dictionary(placed.map { ($0.uid, $0.kind) }, uniquingKeysWith: { a, _ in a })
        placed = list
        if let h = held, !list.contains(where: { $0.uid == h }) { held = nil }
        feet = DecorPlacement.feet(list)
        var a: [Int: DecorAnim] = [:]
        for p in list {
            var x = anim[p.uid] ?? DecorAnim()
            if p.kind == .yarnball, anim[p.uid] == nil { x.heading = .pi / 4 }          // (its strand as exported, until it rolls)
            if p.kind.rolls, !x.moving { x.pos = p.at }
            if p.kind == .kickscooter, !x.carried { x.pos = p.at }
            a[p.uid] = x
        }
        anim = a
        coUsers = coUsers.filter { a[$0.key] != nil }
        progress = progress.filter { a[$0.key] != nil }; tunnelDir = tunnelDir.filter { a[$0.key] != nil }          // (a park exit must not leave a leader's progress / direction behind)
        HopscotchLine.shared.prune(keeping: Set(a.keys))
        occupant = occupant.filter { o in a[o.key] != nil && list.first(where: { $0.uid == o.key })?.kind == oldKinds[o.key] }
        seatOccupant = seatOccupant.filter { so in a[so.key] != nil && list.first(where: { l in l.uid == so.key })?.kind == oldKinds[so.key] }
        RoomLayout.decorFeet = feet
        spheres.removeAll(keepingCapacity: true); RoomLayout.ballSpheres = []; bodyPrev = [:]; bodyVel = [:]          // (the circles are rebuilt by the next tick)
        version &+= 1
    }
    func clear() { set([]); poofs = [] }

    func foot(_ uid: Int) -> DecorFoot? { feet.first { $0.uid == uid } }

    /// The piece a ray (from the camera through a touch) hits: the ray against each piece's footprint box (grown by `slack`, a finger is wider than a pixel) and its
    /// height; the nearest wins. `t` is the distance along `d` (a unit vector).
    func hit(origin o: SIMD3<Float>, dir d: SIMD3<Float>, slack: Float = 0.12) -> (uid: Int, t: Float)? {
        var best: (uid: Int, t: Float)?
        for f in feet {
            let c = position(f), h = f.spec.half
            let lo = SIMD3<Float>(c.x - h.x - slack, 0, c.y - h.y - slack), hi = SIMD3<Float>(c.x + h.x + slack, f.lift + f.spec.height + slack, c.y + h.y + slack)
            var t0: Float = 0, t1: Float = .infinity, ok = true
            for k in 0..<3 {
                if abs(d[k]) < 1e-6 { if o[k] < lo[k] || o[k] > hi[k] { ok = false; break } }
                else {
                    var a = (lo[k] - o[k]) / d[k], b = (hi[k] - o[k]) / d[k]
                    if a > b { swap(&a, &b) }
                    t0 = max(t0, a); t1 = min(t1, b)
                    if t0 > t1 { ok = false; break }
                }
            }
            if ok, best == nil || t0 < best!.t { best = (f.uid, t0) }
        }
        return best
    }
    /// The height of a piece's top surface right now (a beanbag squishes and wobbles when he lands on it).
    func topY(_ uid: Int) -> Float? {
        guard let f = foot(uid) else { return nil }
        return f.kind == .beanbag ? DecorModels.beanbagTop(lift: f.lift, anim: anim[uid] ?? DecorAnim()) : f.lift + f.spec.height
    }
    func kinds(_ k: DecorKind) -> [DecorFoot] { feet.filter { $0.kind == k } }

    /// Where a piece is right now (the ball moves).
    func position(_ f: DecorFoot) -> SIMD2<Float> { f.kind.rolls || anim[f.uid]?.carried == true ? (anim[f.uid]?.pos ?? f.centre) : f.centre }

    // hooks the Jellies call
    func sit(_ uid: Int, _ k: Float) { guard let w = anim[uid]?.sinkWant else { return }; anim[uid]?.sinkWant = max(w, k) }
    /// One seat of a multi-seat piece is sat in (0 / 1).
    func sit(_ uid: Int, seat: Int, _ k: Float) {
        guard anim[uid] != nil else { return }
        anim[uid]!.seatWant[min(max(seat, 0), 1)] = max(anim[uid]!.seatWant[min(max(seat, 0), 1)], k)
        anim[uid]!.sinkWant = max(anim[uid]!.sinkWant, k)
    }
    /// The rocking chair / swing is rocked (level 0...1).
    func rock(_ uid: Int, _ level: Float) { guard anim[uid] != nil else { return }; anim[uid]!.rockWant = max(anim[uid]!.rockWant, level) }
    /// A boop sets the spinning top going.
    func spinTop(_ uid: Int) { guard anim[uid] != nil else { return }; anim[uid]!.spin = 18; anim[uid]!.fallT = -1 }
    /// A kick knocks the block tower over (away from `dir`).
    func tumble(_ uid: Int, direction d: SIMD2<Float>) {
        guard anim[uid] != nil, !anim[uid]!.tumbling, let f = foot(uid), f.kind == .blocks else { return }
        let piv = DecorMeshes.loaded[.blocks]?.parts.map { $0.pivot } ?? [SIMD3(0, 0.18, 0), SIMD3(0, 0.525, 0), SIMD3(0, 0.84, 0), SIMD3(0, 1.125, 0), SIMD3(0, 1.375, 0)]
        var seed = UInt32(truncatingIfNeeded: uid &* 2654435761 &+ 12345)
        func r() -> Float { seed = seed &* 1664525 &+ 1013904223; return Float(seed >> 8) / Float(1 << 24) }
        var out: [TumbleBlock] = []
        let sn = sinf(f.yaw), cs = cosf(f.yaw)          // (a placed piece's quarter turn: the blocks are tumbled in the world's frame from the first step, so no turn is put on them later)
        for (i, v) in piv.enumerated() {
            let sp = 1.5 + 0.6 * Float(i)
            let a = atan2f(d.x, d.y) + (r() - 0.5) * 0.9
            out.append(TumbleBlock(pos: SIMD3(v.x * cs + v.z * sn, v.y, -v.x * sn + v.z * cs), vel: SIMD3(sinf(a) * sp * (0.7 + 0.5 * r()), 2.0 + 0.5 * Float(i), cosf(a) * sp * (0.7 + 0.5 * r())),
                                   yaw: f.yaw, yawV: (r() - 0.5) * 9, roll: 0, rollV: (r() - 0.5) * 12))
        }
        anim[uid]!.blocks = out; anim[uid]!.tumbleT = 0; anim[uid]!.restackT = -1; anim[uid]!.restackBack = false
        onTopple?(f.centre)
    }
    /// The reaction bus hook (SocialRoster.link): the block tower was knocked over, at this floor spot.
    var onTopple: ((SIMD2<Float>) -> Void)?
    func kick(_ uid: Int, _ amount: Float = 1) { guard anim[uid] != nil else { return }; anim[uid]!.kick = max(anim[uid]!.kick, amount); anim[uid]!.kickT = 0 }
    func peek(_ uid: Int, _ k: Float) { guard let w = anim[uid]?.peekWant else { return }; anim[uid]?.peekWant = max(w, k) }
    func kickBall(_ uid: Int, direction d: SIMD2<Float>, speed: Float, by kicker: Int = -1) {
        guard anim[uid] != nil else { return }
        anim[uid]!.vel = d * speed
        anim[uid]!.kicker = kicker; anim[uid]!.kickAge = 0
    }

    /// One step: eases the sits, decays the kicks, rolls the ball (it stays on the visible floor and bounces off solid pieces and the sofa).
    func tick(dt: Float) {
        HopscotchLine.shared.watchdog(dt: dt)          // (park-hopscotch-r1: a line nobody plays in any more does not stay a wall)
        SoccerState.shared.advance(dt)
        toyAdvance(dt)
        ballContactStep(dt: dt)          // (balls are solid: bodies push them, they push each other: Room/DecorField+BallContact.swift)
        for uid in Array(anim.keys) {
            guard var a = anim[uid], let f = foot(uid) else { continue }
            if f.kind == .seesaw { a.rockWant = SeesawRide.shared.tick(uid, dt: dt, field: self) ? 1 : 0 }          // (the plank's ride advances every step, also with nobody on it; rockWant keeps the piece active while it moves)
            if a.active {
                a.sink += (a.sinkWant - a.sink) * min(1, dt * (a.sinkWant > a.sink ? 5 : 3.2))
                if a.sinkWant == 0, a.sink < 0.002 { a.sink = 0 }
                a.sinkWant = 0
                a.peek += (a.peekWant - a.peek) * min(1, dt * 4)
                if a.peekWant == 0, a.peek < 0.002 { a.peek = 0 }
                a.peekWant = 0
                a.kickT += dt
                a.kick *= expf(-dt * 3.2)
                if a.kick < 0.002 { a.kick = 0 }
                // the second batch
                a.seatSink += (a.seatWant - a.seatSink) * min(1, dt * 5)
                for k in 0..<2 where a.seatWant[k] == 0 && a.seatSink[k] < 0.002 { a.seatSink[k] = 0 }
                a.seatWant = .zero
                a.rockT += dt
                if a.rockWant > 0 { a.rockAmp += (a.rockWant - a.rockAmp) * min(1, dt * 2.5) } else { a.rockAmp *= expf(-dt * 0.9); if a.rockAmp < 0.002 { a.rockAmp = 0 } }
                a.rockWant = 0
                if f.kind == .spintop { Self.tickTop(&a, dt: dt) }
                if f.kind == .pinwheel { a.spinAngle += a.spin * dt; a.spin *= expf(-0.7 * dt); if a.spin < 0.4 { a.spin = 0 } }          // (batch 3: it spins down; a boop sets `spin`)
                if f.kind == .blocks { tickBlocks(&a, dt: dt, f: f) }
                if f.kind == .soccerball, a.moving { Self.rollSoccer(&a, dt: dt, uid: uid, feet: feet, bodies: bodies) }
                else if f.kind.rolls, a.moving { Self.roll(&a, dt: dt, ignoring: uid, feet: feet, kind: f.kind, standing: feet.filter { ($0.kind == .blocks && anim[$0.uid]?.tumbling != true) || $0.kind == .spintop }) }          // (toy-sweep-r1: a ball bounces off the standing block stack and the top, it no longer rolls through them)
                if f.kind == .frisbee, a.moving { a.spinAngle += min(simd_length(a.vel), 6) * dt * 2.5 }          // (batch 5: the disc spins flat as it skids)
                if f.kind.carLike, a.moving {
                    let want = atan2f(-a.vel.x, -a.vel.y)
                    var d = want - a.heading
                    while d > .pi { d -= 2 * .pi }; while d < -.pi { d += 2 * .pi }
                    a.heading += d * min(1, dt * 10)
                    a.wheel += simd_length(a.vel) * dt / f.kind.wheelRadius
                }
                if f.kind == .yarnball, a.moving {
                    let want = atan2f(-a.vel.x, -a.vel.y)
                    var d = want - a.heading
                    while d > .pi { d -= 2 * .pi }; while d < -.pi { d += 2 * .pi }
                    a.heading += d * min(1, dt * 6)
                }
                anim[uid] = a
            }
            if f.kind == .soccerball { soccerRestTick(uid, dt: dt) }
        }
    }

    /// The Jellies' floor positions (steer id, xz) this step, for the soccer ball's gentle bumps (the stage sets it in `tickDecor`; the tests set it by hand).
    var bodies: [(id: Int, pos: SIMD2<Float>)] = []
    /// Ball contact bookkeeping (DecorField+BallContact.swift): the circles handed to the resolver, and each body's last position and smoothed velocity.
    var spheres: [BallSphere] = []
    var bodyPrev: [Int: SIMD2<Float>] = [:]
    var bodyVel: [Int: SIMD2<Float>] = [:]
    /// (DecorField+Soccer.swift writes a piece's animation back.)
    func setAnim(_ uid: Int, _ a: DecorAnim) { if anim[uid] != nil { anim[uid] = a } }

    /// The top: spins down, wobbling more as it slows, tips over, lies a moment, rights itself.
    static func tickTop(_ a: inout DecorAnim, dt: Float) {
        if a.fallT >= 0 {
            a.fallT += dt
            if a.fallT > 1.7 { a.fallT = -1; a.spin = 0 }
            return
        }
        guard a.spin > 0 else { return }
        a.spinAngle += a.spin * dt
        a.spin *= expf(-0.45 * dt)
        if a.spin < 2 { a.fallT = 0; a.fallAxis = a.spinAngle.truncatingRemainder(dividingBy: 6.28) }
    }
    /// How far the top leans (rad) and about which horizontal angle: a wobble that grows as it slows, then the fall.
    static func topTilt(_ a: DecorAnim) -> (angle: Float, axis: Float) {
        if a.fallT >= 0 {
            let t = a.fallT
            let tip = t < 0.3 ? smooth(0, 0.3, t) : (t < 1.2 ? 1 : 1 - smooth(1.2, 1.7, t))
            return (0.07 + 0.28 * tip, a.fallAxis)
        }
        if a.spin <= 0 { return (0, 0) }          // at rest it stands upright
        return (0.07 * (1 + 2 * (1 - min(a.spin, 18) / 18)), a.spinAngle * 0.15)
    }

    /// The tower: gravity, a floor, friction; the blocks bump each other, the walls, the furniture and every Jelmiko (they are pushed out of him, never through him); at rest for
    /// ~20 s, then, once the spot is clear of every Jelmiko, the lying blocks shrink away and the stack grows back at its home (toy-sweep-r1: it used to ease back on a timer
    /// through whoever stood there, and the blocks passed through each other and through him).
    static let blockRest: [Float] = [0.18, 0.165, 0.15, 0.135, 0.115]
    func tickBlocks(_ a: inout DecorAnim, dt: Float, f: DecorFoot) {
        guard a.tumbleT >= 0 else { return }
        if held == f.uid { a.blocks = []; a.tumbleT = -1; a.restackT = -1; return }
        let home = f.centre
        let n = a.blocks.count
        // the stack coming back
        if a.restackT >= 0 {
            if !a.restackBack, a.restackT >= 0.5, !homeClear(home, uid: f.uid, margin: 0.1) { a.restackBack = true; a.restackT = 1 - a.restackT }          // (someone stepped in: the stack shrinks away again)
            if a.restackBack {
                a.restackT -= dt / 0.5
                if a.restackT <= 0 { a.restackT = -1; a.restackBack = false; a.tumbleT = Self.restackWait }
            } else {
                a.restackT += dt / 0.5
                if a.restackT >= 1 { a.blocks = []; a.tumbleT = -1; a.restackT = -1; a.kick = max(a.kick, 0.5); a.kickT = 0; return }
            }
            if a.restackT >= 0.5 { return }          // (the stack is growing: nothing lies about any more)
        } else { a.tumbleT += dt }
        let ramp = smooth(0, 0.4, a.tumbleT)          // (they leave the stack before they spin: no corner turns into its neighbour)
        let R = Self.blockRadii
        for i in 0..<n {
            var b = a.blocks[i]
            if b.rest || a.restackT >= 0 { continue }
            b.vel.y -= 9 * dt
            b.pos += b.vel * dt
            b.yaw += b.yawV * dt * ramp; b.roll += b.rollV * dt * ramp
            let rest = Self.blockRest[min(i, 4)]
            if b.pos.y <= rest {
                b.pos.y = rest
                if b.vel.y < -0.8 { b.vel.y *= -0.3 } else { b.vel.y = 0 }
                let k = expf(-4 * dt)
                b.vel.x *= k; b.vel.z *= k; b.yawV *= k; b.rollV *= k
                if b.vel.y == 0, simd_length(SIMD2(b.vel.x, b.vel.z)) < 0.08, abs(b.rollV) < 0.2 {
                    b.vel = .zero; b.rest = true
                    b.roll = (b.roll / (.pi / 2)).rounded() * (.pi / 2)         // settles flat on a face
                }
            }
            a.blocks[i] = b
        }
        // contacts: block <-> block, the room, then the Jelmiko last (what is drawn never overlaps a body)
        for _ in 0..<2 {
            for i in 0..<n { for j in (i + 1)..<n {
                guard let hit = Self.blockOverlap(a.blocks[i], i, a.blocks[j], j) else { continue }
                let nrm = hit.n, pen = hit.pen
                let ri = a.blocks[i].rest, rj = a.blocks[j].rest
                var wi: Float = ri ? 0 : (rj ? 1 : 0.5), wj: Float = rj ? 0 : (ri ? 1 : 0.5)
                if ri && rj { wi = 0.5; wj = 0.5 }
                if abs(nrm.y) > 0.7 { if nrm.y > 0 { wi = 0; wj = 1 } else { wi = 1; wj = 0 } }          // (one lands on the other: the upper one is lifted, the lower stays on the floor)
                a.blocks[i].pos -= nrm * (pen * wi); a.blocks[j].pos += nrm * (pen * wj)
                let rel = simd_dot(a.blocks[i].vel - a.blocks[j].vel, nrm)          // > 0: closing
                if rel > 0 {
                    let share: Float = (ri || rj) ? 1.4 : 0.7          // (a block that meets a lying one takes the whole bounce)
                    if !ri { a.blocks[i].vel -= nrm * rel * share }
                    if !rj { a.blocks[j].vel += nrm * rel * share }
                }
                for k in [i, j] { a.blocks[k].pos.y = max(a.blocks[k].pos.y, Self.blockRest[min(k, 4)]) }
            } }
            for i in 0..<n {
                var w = home + SIMD2(a.blocks[i].pos.x, a.blocks[i].pos.z), v = SIMD2(a.blocks[i].vel.x, a.blocks[i].vel.z)
                blockStatics(&w, &v, r: R[min(i, 4)], uid: f.uid)
                a.blocks[i].pos.x = w.x - home.x; a.blocks[i].pos.z = w.y - home.y; a.blocks[i].vel.x = v.x; a.blocks[i].vel.z = v.y
            }
            for i in 0..<n {
                for body in bodies {
                    let w = home + SIMD2(a.blocks[i].pos.x, a.blocks[i].pos.z), d = w - body.pos, L = simd_length(d), need = Self.blockBodyR + R[min(i, 4)]
                    guard L < need else { continue }
                    let nrm = L > 1e-4 ? d / L : SIMD2<Float>(0, 1)
                    a.blocks[i].pos.x += nrm.x * (need - L); a.blocks[i].pos.z += nrm.y * (need - L)
                    let vn = a.blocks[i].vel.x * nrm.x + a.blocks[i].vel.z * nrm.y
                    if vn < 0 { a.blocks[i].vel.x -= nrm.x * vn * 1.5; a.blocks[i].vel.z -= nrm.y * vn * 1.5 }
                }
            }
        }
        // back into a stack: the spot is clear of every Jelmiko (and the blocks have stopped)
        if a.restackT < 0, a.tumbleT >= Self.restackWait, a.blocks.allSatisfy({ $0.rest }), homeClear(home, uid: f.uid, margin: Self.restackMargin) { a.restackT = 0 }
    }
    /// Nobody stands within (body + stack + margin) of the stack's spot, and no ball lies on it.
    func homeClear(_ home: SIMD2<Float>, uid: Int, margin: Float) -> Bool {
        let stackR: Float = 0.45
        for b in bodies where simd_distance(b.pos, home) < Self.blockBodyR + stackR + margin { return false }
        for o in feet where o.uid != uid && o.kind.rolls && simd_distance(position(o), home) < o.kind.rollRadius + stackR + 0.1 { return false }
        return true
    }
    /// Pushes a block's floor circle (world xz `p`, radius `r`) out of the floor's edges, the sofa, the room's cylinders and every solid piece (it bounces off: `v`).
    func blockStatics(_ p: inout SIMD2<Float>, _ v: inout SIMD2<Float>, r: Float, uid: Int) {
        let zlo: Float = -2.4, zhi: Float = max(3.0, GameCamera.roamFloor?.maxZ ?? 3.0)
        if p.y < zlo + r { p.y = zlo + r; if v.y < 0 { v.y = -v.y * 0.4 } }
        if p.y > zhi - r { p.y = zhi - r; if v.y > 0 { v.y = -v.y * 0.4 } }
        let lim = max(DecorPlacement.visibleHalf(z: p.y) - r, 0)
        if p.x < -lim { p.x = -lim; if v.x < 0 { v.x = -v.x * 0.4 } }
        if p.x > lim { p.x = lim; if v.x > 0 { v.x = -v.x * 0.4 } }
        func bounce(_ sd: Float, _ n: SIMD2<Float>) {
            guard sd < r else { return }
            p += n * (r - sd)
            let vn = simd_dot(v, n)
            if vn < 0 { v -= n * vn * 1.4 }
        }
        let e: Float = 1e-3
        func normal(_ g: (SIMD2<Float>) -> Float) -> SIMD2<Float> {
            let gr = SIMD2(g(p + SIMD2(e, 0)) - g(p - SIMD2(e, 0)), g(p + SIMD2(0, e)) - g(p - SIMD2(0, e)))
            return simd_length(gr) > 1e-6 ? simd_normalize(gr) : SIMD2(0, 1)
        }
        bounce(RoomLayout.sofaDistanceXZ(p), normal(RoomLayout.sofaDistanceXZ))
        for c in feet where c.uid != uid && (c.spec.solid || c.kind == .spintop) { bounce(c.distance(p), normal { c.distance($0) }) }          // (toyfix-r1: the spinning top is not solid for a body but a lying block never lands in it)
        for c in RoomLayout.cylinders {
            let d = p - c.centre, len = simd_length(d)
            bounce(len - c.radius, len > 1e-6 ? d / len : SIMD2(0, 1))
        }
        for o in feet where o.kind.isBallLike && o.uid != uid {          // (a rolling ball nudges the lying blocks aside)
            let q = position(o), d = p - q, len = simd_length(d)
            bounce(len - o.kind.rollRadius, len > 1e-6 ? d / len : SIMD2(0, 1))
        }
    }
    static func roll(_ a: inout DecorAnim, dt: Float, ignoring uid: Int, feet: [DecorFoot], kind: DecorKind = .ball, standing: [DecorFoot] = []) {
        let r = kind.rollRadius
        a.vel *= expf(kind.carLike ? -1.4 * dt : -1.15 * dt)
        if simd_length(a.vel) < 0.06 { a.vel = .zero; return }
        var p = a.pos + a.vel * dt
        // the visible floor
        let zlo: Float = -2.4, zhi: Float = max(3.0, GameCamera.roamFloor?.maxZ ?? 3.0)
        if p.y < zlo + r { p.y = zlo + r; a.vel.y = abs(a.vel.y) * 0.7 }
        if p.y > zhi - r { p.y = zhi - r; a.vel.y = -abs(a.vel.y) * 0.7 }
        let lim = DecorPlacement.visibleHalf(z: p.y) - r
        if p.x < -lim { p.x = -lim; a.vel.x = abs(a.vel.x) * 0.7 }
        if p.x > lim { p.x = lim; a.vel.x = -abs(a.vel.x) * 0.7 }
        // the sofa and the solid pieces
        func bounce(_ sd: Float, _ grad: SIMD2<Float>) {
            guard sd < r else { return }
            let n = simd_length(grad) > 1e-6 ? simd_normalize(grad) : SIMD2<Float>(0, 1)
            p += n * (r - sd)
            let vn = simd_dot(a.vel, n)
            if vn < 0 { a.vel -= n * vn * 1.7 }
        }
        let e: Float = 1e-3
        func grad(_ f: (SIMD2<Float>) -> Float) -> SIMD2<Float> { SIMD2(f(p + SIMD2(e, 0)) - f(p - SIMD2(e, 0)), f(p + SIMD2(0, e)) - f(p - SIMD2(0, e))) }
        bounce(RoomLayout.sofaDistanceXZ(p), grad(RoomLayout.sofaDistanceXZ))
        for c in feet where c.uid != uid && c.spec.solid {
            bounce(c.distance(p), grad { c.distance($0) })
        }
        for c in standing where c.uid != uid { bounce(c.distance(p), grad { c.distance($0) }) }
        for c in RoomLayout.cylinders {
            let d = p - c.centre, len = simd_length(d)
            bounce(len - c.radius, len > 1e-6 ? d / len : SIMD2(0, 1))
        }
        let step = p - a.pos
        let dist = simd_length(step)
        if dist > 1e-6 {
            let dir = step / dist
            let axis = SIMD3<Float>(dir.y, 0, -dir.x)
            a.rot = simd_normalize(simd_quatf(angle: dist / r, axis: axis) * a.rot)
        }
        a.pos = p
    }

    /// The ball came to rest somewhere else: the piece's saved position follows.
    func restingBall() -> (uid: Int, at: SIMD2<Float>)? {
        for f in feet where f.kind.rolls {
            if let a = anim[f.uid], !a.moving, simd_distance(a.pos, f.centre) > 0.05 { return (f.uid, a.pos) }
        }
        return nil
    }
}
