//
//  SoleGroundTests.swift
//  spa-shoes-sunk-r1 (2026-12-06): "He's wearing shoes and they're being sunk in the ground" (the Jelly Spa street). A standing Jelmiko's SOLE must rest on the ground of the scene he
//  stands in: the lowest point of each shoe's shell against that scene's ground plane (cm, negative = sunk; the bare foot's lowest point alongside, for comparison).
//  The ground plane is READ FROM THE DRAWN SCENE (the highest up-facing surface of the scene's static mesh under the foot), never typed in per scene.
//  Self-contained (uses only what the game already has), so the same file measures older commits. SOLEGROUND_PRINT=1 prints every row.
//
import XCTest
import simd
@testable import BobV1

@MainActor
final class SoleGroundTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    static var printRows: Bool { ProcessInfo.processInfo.environment["SOLEGROUND_PRINT"] == "1" }

    /// The highest up-facing surface (normal.y > 0.7) of `m` under (x, z) that is not above `cap`; nil when nothing is there.
    static func ground(_ m: RoomMesh, x: Float, z: Float, cap: Float = 0.6) -> Float? {
        var best: Float?
        let v = m.vertices, ix = m.indices
        var t = 0
        while t + 2 < ix.count {
            let a = v[Int(ix[t])].pos, b = v[Int(ix[t + 1])].pos, c = v[Int(ix[t + 2])].pos
            t += 3
            if x < min(a.x, b.x, c.x) || x > max(a.x, b.x, c.x) || z < min(a.z, b.z, c.z) || z > max(a.z, b.z, c.z) { continue }
            let e1 = SIMD3(b.x - a.x, b.y - a.y, b.z - a.z), e2 = SIMD3(c.x - a.x, c.y - a.y, c.z - a.z)
            let n = simd_cross(e1, e2)
            guard abs(n.y) > 0.7 * simd_length(n), simd_length(n) > 1e-9 else { continue }
            // barycentric in xz
            let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
            guard abs(d) > 1e-12 else { continue }
            let l1 = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d, l2 = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d, l3 = 1 - l1 - l2
            guard l1 >= -1e-5, l2 >= -1e-5, l3 >= -1e-5 else { continue }
            let y = l1 * a.y + l2 * b.y + l3 * c.y
            if y <= cap, y > (best ?? -1e9) { best = y }
        }
        return best
    }

    struct Row { var name: String; var side: Int; var groundY: Float; var shellLowCm: Float; var beanLowCm: Float; var floorYCm: Float }

    /// One standing Jelmiko's two feet against `ground` (nil = the sim's own floor): sole of the shell, lowest bean vertex, in cm.
    static func rows(_ name: String, care: GameCare, actor a: JellyActor, ground: (SIMD2<Float>) -> Float?) -> [Row] {
        guard let beans = care.footBeans(a) else { return [] }
        let sh = care.shoeMesh([a], time: 0)
        let per = sh.vertices.count / 2
        return (0..<2).map { s in
            let w = beans[s]
            let c = w.reduce(SIMD3<Float>.zero, +) / Float(w.count)
            let g = ground(SIMD2(c.x, c.z)) ?? a.sim.floorY
            let lo = (s * per..<(s + 1) * per).map { sh.vertices[$0].pos.y }.min() ?? 0
            return Row(name: name, side: s, groundY: g, shellLowCm: (lo - g) * 100, beanLowCm: ((w.map(\.y).min() ?? 0) - g) * 100, floorYCm: a.sim.floorY * 100)
        }
    }

    // MARK: the Jelly Spa street

    /// Three Jelmiko in shoes walk out of the Spa door and stand on the pavement (the visit as GroomExitTests drives it); at the end of each one's arrival the soles are measured
    /// against the pavement under his feet (the drawn mesh of the street).
    func spaStreet(_ looks: [WearLook], settle: Float = 1.0) -> [Row] {
        let aspect: Float = 603.0 / 1311.0
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: aspect); GameCamera.refreshRoam(aspect: aspect)
        let r = FocusAnyRun(count: 3, peers: true)
        Self.keep.append(r.care); Self.keep.append(r); W2CaptureTests.keep.append(r.care); W2CaptureTests.keep.append(r)
        let care = r.care
        care.bath.wallet.add(500, silent: true)
        for (i, l) in looks.enumerated() where i < 3 {
            care.store.saved.wearables.append(l.rawValue)
            XCTAssertTrue(care.store.wear(l, on: i), "\(l) goes on")
        }
        for (i, a) in r.actors.enumerated() { a.brain?.autonomy = true; a.brain?.restTimer = 1e6; r.place(i, at: JellyRoster.spawnSpots(count: 3)[i]) }
        for _ in 0..<60 { r.tick() }
        let dt = r.actors[0].sim.stepDt
        care.groomBook.fixedDt = dt
        care.groom.openPicker(all: [0, 1, 2]); care.groom.begin(.quick)
        let street = GroomScenery.build(theme: RoomCatalog.groom.theme)
        // every frame from 1 s after his arrival for 3 s: the frame where his lower foot stands lowest = him standing on it (an emote lifts a foot for a moment)
        var best: [Int: [Row]] = [:], seen: [Int: Int] = [:]
        var n = 0
        while n < 60 * 40 {
            r.tick(); care.tickGroom(r.actors, dt: dt); n += 1
            guard care.groom.phase == .reveal else { continue }
            for a in r.actors where !(seen[a.id].map { $0 >= 180 } ?? false) {
                guard let t = care.groomBook.arrivedAt[a.id], care.groom.cheerT - t > settle, let look = care.shoeLook(for: a) else { continue }
                seen[a.id, default: 0] += 1
                let rows = Self.rows("spa \(look)", care: care, actor: a) { Self.ground(street, x: $0.x, z: $0.y) }
                guard rows.count == 2 else { continue }
                let lowest = { (x: [Row]) in x.map(\.beanLowCm).min()! }
                if best[a.id] == nil || abs(lowest(rows)) < abs(lowest(best[a.id]!)) { best[a.id] = rows }
            }
            if seen.count >= min(looks.count, 3), seen.values.allSatisfy({ $0 >= 180 }) { break }
        }
        XCTAssertEqual(best.count, min(looks.count, 3), "everyone arrived on the pavement")
        let out = best.keys.sorted().flatMap { best[$0]! }
        return out
    }

    func testSpaStreetSolesAreOnThePavement() {
        let shoes = [WearLook.sneakerMint, .glitterShoes, .sneakerSun]
        let rows = spaStreet(shoes)
        XCTAssertEqual(rows.count, 6, "three Jelmiko, two feet each")
        for k in stride(from: 0, to: rows.count, by: 2) {
            let pair = [rows[k], rows[k + 1]]
            for r in pair { print(String(format: "SOLEGROUND %@ side %d: groundY %.1f cm, floorY %.1f cm, shell lowest %.2f cm, bare foot lowest %.2f cm", r.name, r.side, r.groundY * 100, r.floorYCm, r.shellLowCm, r.beanLowCm)) }
            // the foot he stands on (a lifted foot is mid-step and floats by design)
            let r = pair.min { $0.beanLowCm < $1.beanLowCm }!
            XCTAssertGreaterThanOrEqual(r.shellLowCm, -2.0, "\(r.name): the sole is sunk into the pavement (the modelled dome is 1.5 cm under the sole)")
            XCTAssertLessThanOrEqual(r.shellLowCm, 0.5, "\(r.name): the sole floats over the pavement")
            XCTAssertGreaterThanOrEqual(r.beanLowCm, -0.5, "\(r.name): the bare foot is sunk into the pavement")
            XCTAssertLessThanOrEqual(r.beanLowCm, 0.5, "\(r.name): the bare foot floats over the pavement")
        }
    }

    // MARK: a rest stand on a flat floor (the home room, and every scene whose sim floor is the drawn ground)

    /// The two soles of a rested rig in `look` against `floorY`: (shell lowest, bare foot lowest) per foot, in cm over the floor.
    static func restStand(_ r: MotionRig, look: WearLook, floorY: Float) -> [(shell: Float, bare: Float)]? {
        guard r.skinner.beansActive, let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner) else { return nil }
        return (0..<2).map { s in
            let b = RoomMeshBuilder(); b.material = .plain
            ShoeModel.build(look, bean: beans[s], floorY: floorY, time: 0, side: s, into: b)
            let lo = b.mesh.vertices.map { $0.pos.y }.min() ?? 0
            return ((lo - floorY) * 100, ((beans[s].map(\.y).min() ?? 0) - floorY) * 100)
        }
    }

    static func restRig(species: Int) -> MotionRig {
        let r = WaveInterruptTests.rig(JellyRoster.feature(species))
        r.brain.species = species
        r.brain.shoesWorn = true
        r.run(3, each: { r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) })
        r.render()
        return r
    }

    /// Every shoe on Bob (species 0) and Moss (species 2), standing in the room: the sole against the floor.
    func testEveryShoeOnBobAndMossStandsOnTheFloor() {
        for sp in [0, 2] {
            let r = Self.restRig(species: sp)
            XCTAssertEqual(r.sim.floorY, 0)
            for look in WearLook.shoes {
                guard let f = Self.restStand(r, look: look, floorY: r.sim.floorY) else { XCTFail("no beans"); continue }
                for (s, x) in f.enumerated() {
                    if Self.printRows || true { print(String(format: "SOLEGROUND room species %d %@ side %d: shell lowest %.2f cm, bare foot lowest %.2f cm", sp, "\(look)", s, x.shell, x.bare)) }
                    XCTAssertGreaterThanOrEqual(x.shell, -2.0, "species \(sp) \(look): sunk")
                    XCTAssertLessThanOrEqual(x.shell, 0.5, "species \(sp) \(look): floating")
                }
            }
        }
    }

    /// The worst shoe on every species 0..<knownCount (27): the same number.
    func testEverySpeciesInTheWorstShoeStandsOnTheFloor() {
        for sp in 0..<JellyRoster.knownCount {
            let r = Self.restRig(species: sp)
            var worstLo: Float = 99, worstHi: Float = -99, loLook = "", hiLook = ""
            for look in WearLook.shoes {
                guard let f = Self.restStand(r, look: look, floorY: r.sim.floorY) else { XCTFail("no beans"); continue }
                for x in f { if x.shell < worstLo { worstLo = x.shell; loLook = "\(look)" }; if x.shell > worstHi { worstHi = x.shell; hiLook = "\(look)" } }
            }
            print(String(format: "SOLEGROUND room species %d: lowest %.2f cm (%@), highest %.2f cm (%@)", sp, worstLo, loLook, worstHi, hiLook))
            XCTAssertGreaterThanOrEqual(worstLo, -2.0, "species \(sp) \(loLook): sunk")
            XCTAssertLessThanOrEqual(worstHi, 0.5, "species \(sp) \(hiLook): floating")
        }
    }

    // MARK: the ground of each scene against the floor the bodies stand on

    /// A scene's drawn ground under the places Jelmiko stand (each point: the highest up-facing surface of the scene's static mesh), against the sim floor (y 0): the sole of a bare foot or a shoe
    /// is at the sim floor, so this is how far the pictured ground is above (+) / below (-) it. 2.5 cm = the home rug (0.022), the highest ground anyone stands on by design.
    static func sceneGrounds() -> [(name: String, lo: Float, hi: Float)] {
        func grid(_ xs: ClosedRange<Float>, _ zs: ClosedRange<Float>) -> [SIMD2<Float>] {
            var p: [SIMD2<Float>] = []
            for xi in 0...6 { for zi in 0...6 { p.append(SIMD2(xs.lowerBound + (xs.upperBound - xs.lowerBound) * Float(xi) / 6, zs.lowerBound + (zs.upperBound - zs.lowerBound) * Float(zi) / 6)) } }
            return p
        }
        func range(_ name: String, _ m: RoomMesh, _ pts: [SIMD2<Float>]) -> (String, Float, Float) {
            let g = pts.compactMap { ground(m, x: $0.x, z: $0.y, cap: 0.3) }
            return (name, g.min() ?? 0, g.max() ?? 0)
        }
        var out: [(String, Float, Float)] = []
        out.append(range("home", RoomGeometry.build(theme: RoomCatalog.home.theme, def: RoomCatalog.home), JellyRoster.spawnSpots(count: 3) + grid(-2...2, -1...2.5)))
        out.append(range("park", ParkScenery.build(theme: RoomCatalog.park.theme), grid(-3...3, -3...3)))
        out.append(range("cafe", RoomGeometry.build(theme: RoomCatalog.cafe.theme, def: RoomCatalog.cafe), grid(-2...2, -1...2.5)))
        out.append(range("beach", BeachScenery.build(theme: RoomCatalog.beach.theme), grid(-3...3, -3...3)))
        out.append(range("camp", CampScenery.build(theme: RoomCatalog.camp.theme), grid(-3...3, -3...3)))
        out.append(range("show stage", ShowModels.build(), ShowStage.spots(bodies: 3) + grid(-1.5...1.5, -1.5...1.5)))
        out.append(range("race track", RaceModels.build(course: .puddle), grid(-1.5...1.5, RaceTuning.puddleStartZ...(RaceTuning.puddleStartZ + 3))))
        out.append(range("jelly spa street", GroomScenery.build(theme: RoomCatalog.groom.theme), grid(-3...3, (GroomScenery.frontZ + 0.6)...(GroomScenery.curbZ - 0.9))))
        return out
    }

    func testEveryScenesGroundIsWhereTheSolesAre() {
        for g in Self.sceneGrounds() {
            print(String(format: "SOLEGROUND scene %@: drawn ground %.1f..%.1f cm under the standing places, sim floor 0 cm", g.name, g.lo * 100, g.hi * 100))
            XCTAssertLessThanOrEqual(g.hi, 0.025, "\(g.name): the ground stands above the soles")
            XCTAssertGreaterThanOrEqual(g.lo, -0.025, "\(g.name): the ground stands under the soles")
            if g.name == "jelly spa street" { XCTAssertGreaterThanOrEqual(g.lo, -0.003, g.name); XCTAssertLessThanOrEqual(g.hi, 0.008, "\(g.name): flags at 0, the doormat 0.6 cm") }
        }
    }
}
