//
//  ParkProps.swift
//  park-props-r1: the park's solid props in one table, and what keeps a body out of each one. A body's walk is only ever kept out of a prop by the floor rules (`RoomLayout.resolve`: the room's
//  boxes / cylinders, the placed decor's feet) or by the roaming floor's own edge (`GameCamera.roamRect`, the polygon). Every solid prop must be one of the two; `ParkPropsTests` walks this table.
//  The scenery's own numbers are in ParkRoom.swift / ParkNature.swift (the mesh is pinned by ParkMeshGoldenTests, so the table copies them, it does not move them).
//

import simd

nonisolated enum ParkProps {
    enum Cover: Equatable {
        case collider          // a box in `RoomCatalog.park.boxes` (RoomLayout.resolve pushes every body out of it)
        case decorFoot         // a placed decor piece with a solid foot (`ParkToys.placed`)
        case floorEdge         // stands wholly outside the roaming floor, whose edge keeps every body centre a body radius away
    }
    struct Prop {
        var name: String
        var centre: SIMD2<Float>
        var half: SIMD2<Float>          // the solid core's half extents (x, z): a trunk, a post, a bench, a hedge, a shrub's heart
        var cover: Cover
    }

    /// The lamp post beside the bench: base plate 0.14 across, a slim post. (park-props-r1: it had no obstacle; the roaming floor never reached it, but a body that walks past the floor's back edge would stand in it.)
    static let lampAt = SIMD2<Float>(ParkScenery.benchX + 1.72, -4.85)
    static let lampHalf: Float = 0.14
    /// The lamp's collider: a small square (the park's `cylinders` stay empty: ParkRoomFloorTests pins that).
    static var lampBox: RoomLayout.RoundedBox { .init(centre: SIMD3(lampAt.x, 1.2, lampAt.y), halfExtents: SIMD3(lampHalf, 1.2, lampHalf), radius: 0.05) }

    /// Every solid prop of the park. Positions are the scenery's (ParkScenery.build): the bench behind the back hedge, two clipped hedges and the post-and-rail fence at the back, the planted and hero trees,
    /// the shrubs at the edges, the entrance hedge and piers, the slide. The seesaw is not in the park (`ParkPlayTuning.seesawInPark`), the hopscotch court is paint (a wall only while a game is on:
    /// HopscotchTuning.walled), the player's own toys are decor feet like the slide.
    static var all: [Prop] {
        [
            Prop(name: "lamp post", centre: lampAt, half: SIMD2(lampHalf, lampHalf), cover: .collider),
            Prop(name: "bench", centre: ParkOpen.benchAt, half: SIMD2(1.35, 0.35), cover: .floorEdge),
            Prop(name: "back hedge left", centre: SIMD2(-2.4, -6.0), half: SIMD2(0.8, 0.5), cover: .floorEdge),
            Prop(name: "back hedge right", centre: SIMD2(0.8, -6.05), half: SIMD2(0.8, 0.5), cover: .floorEdge),
            Prop(name: "back fence", centre: SIMD2(0, -6.45), half: SIMD2(14, 0.08), cover: .floorEdge),
            Prop(name: "feature tree beech", centre: SIMD2(2.5, -7.7), half: SIMD2(0.35, 0.35), cover: .floorEdge),
            Prop(name: "feature tree birch", centre: SIMD2(5.3, -7.4), half: SIMD2(0.35, 0.35), cover: .floorEdge),
            Prop(name: "feature tree far oak", centre: SIMD2(-0.2, -8.9), half: SIMD2(0.35, 0.35), cover: .floorEdge),
            Prop(name: "hero oak left", centre: SIMD2(-6.4, -3.2), half: SIMD2(0.4, 0.4), cover: .floorEdge),
            Prop(name: "hero beech right", centre: SIMD2(6.9, -1.4), half: SIMD2(0.4, 0.4), cover: .floorEdge),
            Prop(name: "shrub back left", centre: SIMD2(-6.0, -4.6), half: SIMD2(0.8, 0.8), cover: .floorEdge),
            Prop(name: "shrub left", centre: SIMD2(-5.6, 1.6), half: SIMD2(0.7, 0.7), cover: .floorEdge),
            Prop(name: "shrub right", centre: SIMD2(5.6, 3.4), half: SIMD2(0.7, 0.7), cover: .floorEdge),
            Prop(name: "shrub front left", centre: SIMD2(-5.2, 8.45), half: SIMD2(0.6, 0.6), cover: .floorEdge),
            Prop(name: "entrance hedge", centre: SIMD2(0, 8.0), half: SIMD2(14, 0.5), cover: .floorEdge),
            Prop(name: "slide", centre: SIMD2(2.9, ParkOpen.slideZ), half: SIMD2(0.8, 1.4), cover: .decorFoot),
        ]
    }
}
