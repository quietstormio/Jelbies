//
//  GameCare+Shoes.swift
//  Feeds the worn shoes (Room/ShoeModel.swift) to the room renderer: for every Jelly that wears a look in the feet slot, the shell is built from his
//  foot beans' world vertices and uploaded with the other props. Shoes show in the room AND on the track (only on the player's racer: the borrowed
//  rival bodies keep their tint and need no shoes), never in the wash.
//

import Foundation
import simd

extension GameCare {
    /// The 418 world vertices of each foot (nil until the body's foot geometry exists). The beans blend from the rigid rest foot to the world-driven bean.
    func footBeans(_ a: JellyActor, drawn: ((JellyActor) -> UnsafePointer<Float>?)? = nil) -> [[SIMD3<Float>]]? {
        guard let b = a.brain else { return nil }
        return Self.footBeans(brain: b, sim: a.sim, skinner: a.skinner, drawn: drawn?(a))
    }
    /// `drawn`: the skinned dyn buffer of this frame. The shell is then built from the bean vertices as DRAWN (blend, jiggle and the drawn-space guard included), so a shoe can never drift off the leg it wears.
    static func footBeans(brain b: BlobBrain, sim: SoftBody, skinner sk: Skinner, drawn: UnsafePointer<Float>? = nil) -> [[SIMD3<Float>]]? {
        if !b.geom.valid { b.geom = FootGeom(sim: sim) }
        guard b.geom.valid else { return nil }
        var rigid: [[SIMD3<Float>]] = [[SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount), [SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount)]
        b.fillBeansRigid(sim, into: &rigid, tuck: 0, recordBoot: false)
        guard sk.beansActive else { return rigid }
        if let d = drawn, sk.beanFirst.count == 2 {
            for s in 0..<2 { let f = sk.beanFirst[s]; for i in 0..<FootBean.vertexCount { let o = 6 * (f + i); rigid[s][i] = SIMD3(d[o], d[o + 1], d[o + 2]) } }
            let reading = Self.bootFoot(&rigid, brain: b, blend: sk.beanBlend)          // (the leg the tuck reads is the DRAWN one)
            Self.poofShoes(&rigid, brain: b, time: sim.time, reading: reading)
            return rigid
        }
        // the SAME blend the skin draws (Skinner.update): beanStart -> beanPos by the bean blend, so the shell is grown from the foot that is on screen
        let bl = sk.beanBlend
        guard sk.beanStart.count == 2, sk.beanStart[0].count == FootBean.vertexCount, sk.beanPos.count == 2, sk.beanPos[0].count == FootBean.vertexCount else { return rigid }
        for s in 0..<2 { for i in 0..<FootBean.vertexCount { let a = sk.beanStart[s][i]; rigid[s][i] = a + (sk.beanPos[s][i] - a) * bl } }
        let reading = Self.bootFoot(&rigid, brain: b, blend: bl)
        Self.poofShoes(&rigid, brain: b, time: sim.time, reading: reading)
        return rigid
    }

    /// (`-ShoeTuck today`, GameCare+ShoeTuck.swift: the per-frame formula this file always had; the default is now the time-based eased tuck there.)
    /// shoe-look-r1 (`-ShoeFoot boot|drawn`, env SHOEFOOT; default boot): the shell is grown on the BOOT-shaped foot, not on the ball the lifted foot morphs into. `w` (the drawn bean's vertices) gets the
    /// per-vertex offset the brain stored when it placed the bean (BlobBrain.shoeBootDelta, as the producer last left it), weighted by the skin's bean blend. Returns the DRAWN bean as it was (what ShoeTuck reads), or
    /// nil when nothing changed (`drawn` mode, a planted foot, no fresh offset): then the shell input is exactly what it always was.
    static func bootFoot(_ w: inout [[SIMD3<Float>]], brain b: BlobBrain, blend: Float) -> [[SIMD3<Float>]]? {
        b.shoeBootApplied = [false, false]
        guard BlobBrain.shoeFootBoot, b.shoeBootActive[0] || b.shoeBootActive[1] else { return nil }          // (no "this tick only" rule: a held Jelmiko's beans are not re-placed every tick and keep their offset until a producer changes it; RestStand puts the live one back after a picture)
        let drawn = w
        for s in 0..<2 where b.shoeBootActive[s] && b.shoeBootDelta[s].count == FootBean.vertexCount && w[s].count == FootBean.vertexCount {
            b.shoeBootApplied[s] = true
            for i in 0..<FootBean.vertexCount { w[s][i] += b.shoeBootDelta[s][i] * blend }
            // the rounded foot bulges up to 1.5 cm past the boot at the rings where it blends back to the boot (rings 7-8): wherever the drawn bean stands outside the boot surface the shell goes out to it, so the
            // bare foot never shows through the shoe's upper (measured: BlobBrain / testBallVersusBootByRing)
            let n = ShoeModel.normals(w[s])
            for i in 0..<FootBean.vertexCount {
                let bulge = simd_dot(drawn[s][i] - w[s][i], n[i])
                if bulge > 0 { w[s][i] += n[i] * bulge }
            }
        }
        return drawn
    }

    /// 2026-10-28 (legs stay legs): in a flip the body is upside down for most of the flight and the shoe soles would show as black discs on its side / two
    /// sneakers on top of the head. While the leg points more than ~30 degrees away from straight down the shoe shrinks into the top of the leg (the leg itself stays a leg), and
    /// grows back as the leg comes down to the floor (smooth in the angle, so no pop). Only while a spin move owns the body: the walk and every other move are untouched.
    static func poofShoesToday(_ w: inout [[SIMD3<Float>]], brain b: BlobBrain, reading: [[SIMD3<Float>]]? = nil) {
        guard b.gait.isSpinMove, BlobBrain.forceLegsFix else { return }
        let rd = reading ?? w          // (the angle is read off the drawn leg)
        for s in 0..<w.count where w[s].count == FootBean.vertexCount {
            let hip = (Self.shoeTuckPivotDrawn ? rd : w)[s][FootBean.vertexCount - 1]
            let d = rd[s][0] - rd[s][FootBean.vertexCount - 1], l = simd_length(d)
            guard l > 1e-4 else { continue }
            let down = -d.y / l
            let k = smooth01((down - 0.35) / 0.5)
            if k >= 0.999 { continue }
            let f = max(k, 0.02)
            for i in w[s].indices { w[s][i] = hip + (w[s][i] - hip) * f }
        }
    }

    /// Does this actor wear shoes on screen right now?
    func shoeLook(for a: JellyActor) -> WearLook? {
        if let c = CampBook.shared.bodies[a.id] { return c.worn[.feet] }          // a Camp yard body wears its copied shoes (Park/CampLook.swift)
        if race.active, a.id != race.playerID, raceBook.onTrack.contains(a.id) { return nil }          // (only the rivals ON the track go shoeless: a housemate in the room keeps his own shoes through the race's fade out / in)
        if show.active, a.id != show.playerID { return showHides(a.id) ? nil : showBook.rivalOutfits[a.id]?[.feet] }          // a borrowed rival body on the stage is somebody else's Jelbie: no shoes of ours, only her own (show-rivals-dress-r1)
        if bath.active, bath.targetID == a.id { return nil }
        if parkHides(a.id) { return nil }          // at home while the park is on
        return store.worn(a.id, .feet)
    }

    /// What a foot's shoe looked like when it was last built: while the bean has not moved (a Jelly standing still, a sitter, a sleeper) the shell is reused.
    struct ShoeEntry { var look: WearLook; var floorY: Float; var bean: [SIMD3<Float>]; var mesh: RoomMesh }

    /// The world-space shoe mesh of every wearing Jelly (tests and captures).
    func shoeMesh(_ actors: [JellyActor], time: Float, drawn: ((JellyActor) -> UnsafePointer<Float>?)? = nil) -> RoomMesh { shoeFrame(actors, time: time, drawn: drawn).mesh }

    /// The mesh and whether it differs from the one drawn last frame (a foot moved, a look changed, someone put shoes on or took them off, glitter twinkles).
    func shoeFrame(_ actors: [JellyActor], time: Float, drawn: ((JellyActor) -> UnsafePointer<Float>?)? = nil) -> (mesh: RoomMesh, changed: Bool) {
        let b = RoomMeshBuilder(); b.material = .plain
        var changed = false, sig: [Int] = []
        for a in actors {
            guard let look = shoeLook(for: a), let beans = footBeans(a, drawn: drawn) else { continue }
            let li = WearLook.allCases.firstIndex(of: look) ?? 0
            let bodyCol = a.appearance?.flesh ?? SIMD3<Float>(0.35, 0.5, 0.9)
            for s in 0..<2 {
                let key = a.id * 2 + s
                sig.append(key * 16 + li)
                let w = beans[s], floorY = a.sim.floorY
                if !ShoeArt.isAnimated(look), let e = shoeCache[key], e.look == look, e.floorY == floorY, e.bean.count == w.count, Self.sameBean(e.bean, w) {
                    shoeStats.reused += 1
                    let base = UInt32(b.mesh.vertices.count)
                    b.mesh.vertices += e.mesh.vertices
                    b.mesh.indices += e.mesh.indices.map { $0 + base }
                } else {
                    let sub = RoomMeshBuilder(); sub.material = .plain
                    ShoeModel.buildShell(look, bean: w, floorY: floorY, body: bodyCol, time: time, gpuPaint: true, side: s, into: sub)
                    shoeCache[key] = ShoeEntry(look: look, floorY: floorY, bean: w, mesh: sub.mesh)
                    shoeStats.rebuilt += 1; changed = true
                    let base = UInt32(b.mesh.vertices.count)
                    b.mesh.vertices += sub.mesh.vertices
                    b.mesh.indices += sub.mesh.indices.map { $0 + base }
                }
                if ShoeArt.isAnimated(look) { changed = true }          // the lamp cycles and the sequins twinkle every frame
                if !ShoeArt.hasArt(look), look == .glitterShoes { ShoeModel.addSparkles(b, bean: w, time: time, side: s); changed = true }
            }
        }
        if sig != shoeSig { changed = true; shoeSig = sig }
        return (b.mesh, changed)
    }
    static func sameBean(_ a: [SIMD3<Float>], _ b: [SIMD3<Float>]) -> Bool {
        for i in a.indices where simd_distance_squared(a[i], b[i]) > 1e-8 { return false }
        return true
    }

    /// After the frame's last sim step.
    func refreshShoes(_ actors: [JellyActor], renderer: MelonRenderer?, time: Float) {
        guard let room = renderer?.room else { return }
        let any = !room.bathVisible && actors.contains { shoeLook(for: $0) != nil }          // not in the wash scene (the bodies of the others are not drawn there); the track keeps them
        guard any || shoesDrawn else { return }
        if any {
            let f = shoeFrame(actors, time: time, drawn: { [weak renderer] a in renderer?.skinPointer(body: a.id) })
            if f.changed || !shoesDrawn { room.setShoes(f.mesh) }              // nothing moved: the buffer from last frame is still right
        } else {
            room.setShoes(RoomMesh()); shoeCache = [:]; shoeSig = []
        }
        shoesDrawn = any
    }
}
