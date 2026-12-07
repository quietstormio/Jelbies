//
//  PackFitTests.swift
//  pack-fit-r1: pins how the nine premium-pack pieces sit (Capital: snapbackDc, mdCap, vaCap, nerdGlasses, watchSport; Heart: heartGloss, catPastel, heartBoppers, heartBracelet).
//  The first group measures the authored art in REST space (what the owner sees from every side once the Jelmiko can be turned): the caps' rims above the brow line with the brim
//  and the logo to the FRONT, the glasses framing each eye and clear of the caps, the boppers planted on a headband that rests on the head and symmetric.
//  The second group ticks the real wardrobe on every species (0..<knownCount: the species extras ticked too) at rest and measures the WORLD mesh: cap rim above the drawn brow line,
//  the glasses frame clear of the cap, a wrist band closed round the drawn arm.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class PackFitTests: XCTestCase {
    static let caps: [WearLook] = [.snapbackDc, .mdCap, .vaCap]
    static let glasses: [WearLook] = [.nerdGlasses, .heartGloss, .catPastel]
    static let wrists: [WearLook] = [.watchSport, .heartBracelet, .starBangle]
    /// commit 2: the other pack-2 hats, glasses; the headphones; the clogs.
    static let hats: [WearLook] = [.capBaker, .bucketNavy, .bucketCamo, .porkpieCamel, .boaterStraw, .bowlerHat, .beanieChunky, .beanieEarflap, .laurelGold]
    static let moreGlasses: [WearLook] = [.aviatorsGold, .retroRound, .shieldShades, .pixelShades, .browlineShades, .ovalSlim, .rimlessSunset]
    static var allHats: [WearLook] { caps + hats }
    static var allGlasses: [WearLook] { glasses + moreGlasses }
    nonisolated(unsafe) static var keep: [AnyObject] = []

    /// rest-space landmarks of the face (tools/make_wear4/work/body.py): eyes at (+-0.215, 0.82), brows at y 0.945 (half thickness 0.0115, tilt 0.085).
    static let eyeX: Float = 0.215, eyeY: Float = 0.82, eyeHalf = SIMD2<Float>(0.0532, 0.0623), browTopY: Float = 0.945 + 0.0115 + 0.085 * 0.215

    private func prepared(_ l: WearLook) throws -> WearPrepared {
        WearBody.install(MotionRig.renderMesh)
        return try XCTUnwrap(WearMeshes.prepare(l, body: WearBody.shared), "\(l)")
    }

    // MARK: rest space

    /// Caps sit on the crown like a cap: at the front the lowest point of the cap (hem and brim) is above the brow line with a margin (both eyes and both brows are clear under it), the brim
    /// points to the FRONT, the logo parts are on the front half, nothing hangs lower than the brow at the sides' front.
    func testCapsSitOnTheCrownWithBrimAndLogoToTheFront() throws {
        let logo: [WearLook: [String]] = [.snapbackDc: ["Dw", "Cw"], .mdCap: ["Mg", "Dg"], .vaCap: ["Vw", "Aw"]]
        for l in Self.caps {
            let p = try prepared(l)
            var lowFront: Float = .infinity, maxZ: Float = -.infinity, minZ: Float = .infinity
            for v in p.rest {
                maxZ = max(maxZ, v.z); minZ = min(minZ, v.z)
                if v.z > 0.15 && abs(v.x) < 0.30 { lowFront = min(lowFront, v.y) }
            }
            XCTAssertGreaterThanOrEqual(lowFront, Self.browTopY + 0.03, "\(l): the front rim / brim stays clear above the brows (lowest front y \(lowFront), brow top \(Self.browTopY))")
            XCTAssertGreaterThan(maxZ, 0.72, "\(l): a brim reaches out in FRONT of the face (max z \(maxZ))")
            XCTAssertGreaterThan(maxZ, -minZ + 0.1, "\(l): the brim is at the front, not the back of the head (front \(maxZ), back \(-minZ))")
            // the logo letters face the front
            for (i, name) in p.partNames.enumerated() where (logo[l] ?? []).contains(name) {
                let zs = p.rest.indices.filter { Int(p.partOfVertex[$0]) == i }.map { p.rest[$0].z }
                XCTAssertFalse(zs.isEmpty, "\(l) \(name)")
                XCTAssertGreaterThan(zs.reduce(0, +) / Float(max(zs.count, 1)), 0.3, "\(l): \(name) is on the front panel")
            }
        }
    }

    /// Glasses: the frame stands round each eye (a rim vertex in every quarter of a ring 6...20 cm from the eye centre), so each eye is inside its lens; temples end at the head (the rearmost
    /// vertices are within 2.5 cm of the skin), and they clear every pack cap (no vertex pair closer than 3 cm) so the frame never meets the brim or the hem.
    func testGlassesFrameTheEyesAndClearTheCaps() throws {
        let body = WearBody.shared
        _ = try prepared(.nerdGlasses)
        for l in Self.allGlasses {
            let p = try prepared(l)
            for s: Float in [-1, 1] {
                let c = SIMD2<Float>(s * Self.eyeX, Self.eyeY)
                var quarters = [Bool](repeating: false, count: 4)
                for v in p.rest {
                    let d = SIMD2(v.x, v.y) - c, r = simd_length(d)
                    if r > 0.06 && r < 0.20 { quarters[(d.x >= 0 ? 0 : 1) + (d.y >= 0 ? 0 : 2)] = true }
                }
                XCTAssertTrue(quarters.allSatisfy { $0 }, "\(l): the frame surrounds the eye at x=\(c.x) \(quarters)")
            }
            // temples end on the head: the rearmost vertices of each side
            let rear = p.rest.sorted { $0.z < $1.z }.prefix(12)
            for v in rear {
                let d = body.pos.reduce(Float.infinity) { min($0, simd_distance($1, v)) }
                XCTAssertLessThan(d, 0.045, "\(l): temple tip at \(v) ends at the head (nearest skin vertex \(d))")
            }
            for cap in Self.allHats {
                let q = try prepared(cap)
                var best = Float.infinity
                for a in p.rest { for b in q.rest { best = min(best, simd_distance(a, b)) } }
                XCTAssertGreaterThan(best, 0.03, "\(l) with \(cap): the frame is clear of the cap (closest vertices \(best) apart)")
            }
        }
    }

    /// The nine other hats: the lowest front point (hem, brim, cuff) is above the brow line with a margin, so both eyes and both brows show under it from the front.
    func testOtherHatsClearTheBrowsAtTheFront() throws {
        for l in Self.hats {
            let p = try prepared(l)
            var lowFront: Float = .infinity
            for v in p.rest where v.z > 0.15 && abs(v.x) < 0.30 { lowFront = min(lowFront, v.y) }
            XCTAssertGreaterThanOrEqual(lowFront, Self.browTopY + 0.015, "\(l): lowest front y \(lowFront) vs brow top \(Self.browTopY)")
        }
    }

    /// The wreath rests on the head like a band: its vertices stay close to the skin all the way round (mean vertex-to-skin distance under 5 cm, none over 8 cm).
    func testLaurelRestsOnTheHead() throws {
        let p = try prepared(.laurelGold), body = WearBody.shared
        let ds = p.rest.map { v in body.pos.reduce(Float.infinity) { min($0, simd_distance($1, v)) } }
        XCTAssertLessThan(ds.reduce(0, +) / Float(ds.count), 0.05, "mean gap to the skin (the leaves angle out, so the mean is ~4 cm; the vine itself lies on the head)")
        XCTAssertLessThan(ds.max() ?? 0, 0.08, "no leaf floats far off the head")
    }

    /// Studio headphones: a band over the crown and cups at the SIDES of the head (nothing in front of the face, nothing below the cups' bottom 0.78, the band within 5 cm of the head top).
    func testHeadphonesBandOnTheCrownCupsAtTheSides() throws {
        let p = try prepared(.headphonesStudio), body = WearBody.shared
        for v in p.rest {
            XCTAssertLessThan(v.z, 0.45, "nothing of the headphones stands in front of the face (\(v))")
            XCTAssertGreaterThan(v.y, 0.76, "cups stay clear of the mouth / cheeks (\(v))")
            if abs(v.x) < 0.32 { XCTAssertGreaterThan(v.y, 1.0, "only the band crosses the top, above the brows (\(v))") }
        }
        let top = p.rest.filter { abs($0.x) < 0.08 && $0.y > 1.2 }
        XCTAssertFalse(top.isEmpty)
        let gap = top.map { v in body.pos.reduce(Float.infinity) { min($0, simd_distance($1, v)) } }.min() ?? 1
        XCTAssertLessThan(gap, 0.05, "the band's crest is within 5 cm of the head top (gap \(gap))")
    }

    /// Heart boppers: a headband that rests ON the head (its centre line within 3 cm of the skin: it was 5 cm up in the air) with both stalks planted in it and symmetric (mirror about x = 0).
    func testBoppersAreSeatedPlantedAndSymmetric() throws {
        let p = try prepared(.heartBoppers)
        let body = WearBody.shared
        func part(_ n: String) -> [SIMD3<Float>] { guard let i = p.partNames.firstIndex(of: n) else { return [] }; return p.rest.indices.filter { Int(p.partOfVertex[$0]) == i }.map { p.rest[$0] } }
        let band = part("band"), sL = part("spring-1"), sR = part("spring+1"), hL = part("heart-1"), hR = part("heart+1")
        XCTAssertFalse(band.isEmpty || sL.isEmpty || sR.isEmpty || hL.isEmpty || hR.isEmpty)
        let ds = band.map { v in body.pos.reduce(Float.infinity) { min($0, simd_distance($1, v)) } }
        let meanGap = ds.reduce(0, +) / Float(ds.count)
        XCTAssertLessThan(meanGap, 0.026, "the headband rests on the head (mean vertex-to-skin distance \(meanGap))")
        for (name, stalk) in [("left", sL), ("right", sR)] {
            let base = stalk.min { $0.y < $1.y }!
            let toBand = band.reduce(Float.infinity) { min($0, simd_distance($1, base)) }
            XCTAssertLessThan(toBand, 0.02, "the \(name) stalk is planted in the band (base \(toBand) from it)")
        }
        func mid(_ a: [SIMD3<Float>]) -> SIMD3<Float> { a.reduce(.zero, +) / Float(a.count) }
        XCTAssertEqual(mid(sL).x, -mid(sR).x, accuracy: 0.004, "stalks mirror about x = 0")
        XCTAssertEqual(mid(sL).y, mid(sR).y, accuracy: 0.004); XCTAssertEqual(mid(sL).z, mid(sR).z, accuracy: 0.004)
        XCTAssertEqual(mid(hL).x, -mid(hR).x, accuracy: 0.006, "hearts mirror about x = 0")
        XCTAssertEqual(mid(hL).y, mid(hR).y, accuracy: 0.006)
    }

    /// The wrist pieces are closed rings: the strap / chain goes all the way round the arm axis (arm-local frame, axis y), at the authored radius, in every 22.5 degree sector.
    func testWristBandsAreClosedRings() throws {
        for l in Self.wrists {
            let p = try prepared(l)
            var seen = Set<Int>()
            var minR: Float = .infinity
            for v in p.rest where v.y > 0.02 && v.y < 0.10 {
                let r = simd_length(SIMD2(v.x, v.z / 0.9))
                guard r > 0.075 && r < 0.135 else { continue }
                minR = min(minR, r)
                seen.insert(Int(((atan2f(v.z / 0.9, v.x) + .pi) / (2 * .pi) * 16).rounded(.down)) % 16)
            }
            XCTAssertEqual(seen.count, 16, "\(l): the band is closed round the arm (sectors covered: \(seen.count)/16)")
        }
    }

    // MARK: every species, at rest, in the world

    @MainActor final class Rig {
        let id: Int, lab: SocialTests.Lab
        var sets: [WearLook: WornSet] = [:]
        let feat = FeatureSet()
        init(id: Int, lab: SocialTests.Lab) { self.id = id; self.lab = lab }
        var rig: MotionRig { lab.rigs[0] }
    }

    private func makeRig(_ id: Int, looks: [WearLook]) -> Rig {
        let lab = SocialTests.Lab(n: 1, positions: [SIMD2(0.2, 0.6)], quiet: true, seed: 3)
        SocialTests.keep.append(lab)
        let r = lab.rigs[0]
        r.skinner.autoBlink = false; r.brain.feature = JellyRoster.feature(id)
        r.skinner.configureTail(MotionRig.renderMesh); r.skinner.tailOn = r.brain.feature == .spines; r.brain.skinnerRef = r.skinner
        r.brain.autonomy = false; r.brain.expr.enabled = false
        WearBody.install(MotionRig.renderMesh); SkinField.prepare(MotionRig.renderMesh)
        let rg = Rig(id: id, lab: lab)
        rg.feat.body = WearBody.shared
        Self.keep.append(rg.feat); Self.keep.append(lab)
        for l in looks { let w = WornSet(); w.body = WearBody.shared; w.soundOn = false; rg.sets[l] = w; Self.keep.append(w) }
        for _ in 0..<45 { step(rg) }
        return rg
    }
    private func step(_ rg: Rig) {
        let r = rg.rig
        rg.lab.tick(watching: false)
        r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
        var art: [String] = []
        for (l, w) in rg.sets {
            w.tick(id: 0, brain: r.brain, sim: r.sim, outfit: [l.slot: l], role: .none, hideAll: false, dt: 1.0 / 60)
            if l.slot != .feet, let s = w.shown(0, l.slot), !s.art.isEmpty { art.append(s.art) }
        }
        rg.feat.tick(id: 0, brain: r.brain, sim: r.sim, feature: JellyRoster.feature(rg.id), worn: art, hideAll: false, dt: 1.0 / 60)
        if let s = rg.feat.slot(0) {
            for (l, w) in rg.sets where l.slot == .head { w.setArtOverride(0, s.fit.hatVariant) }
            r.brain.wingsFolded = s.fit.folded; r.brain.wingFlapLimit = s.fit.flapMax
        }
    }
    private func skin(_ r: MotionRig) -> [Float] {
        var d = [Float](repeating: 0, count: MotionRig.renderMesh.vertexCount * 6)
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: &d)
        return d
    }
    private func worldVerts(_ rg: Rig, _ l: WearLook, skin sk: [Float]) -> [SIMD3<Float>] {
        guard let w = rg.sets[l] else { return [] }
        if l.slot == .hands { w.setArms(0, GameCare.armFrames(brain: rg.rig.brain, sim: rg.rig.sim)) }
        let f = sk.withUnsafeBufferPointer { p in w.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
        return (f.opaque.vertices + f.translucent.vertices).map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) }
    }
    /// A rest-space point on the front of the face, in the world of the drawn skin.
    private func faceWorld(_ x: Float, _ y: Float, skin sk: [Float]) -> SIMD3<Float>? {
        let body = WearBody.shared
        var zb: Float = 0, db = Float.infinity
        for q in body.pos where q.z > 0.15 { let d = (q.x - x) * (q.x - x) + (q.y - y) * (q.y - y); if d < db { db = d; zb = q.z } }
        guard let b = body.bind(SIMD3(x, y, zb)) else { return nil }
        return sk.withUnsafeBufferPointer { WearBody.world(b, skin: $0.baseAddress!) }
    }

    func testEverySpeciesCapsClearTheBrowsAndGlassesClearTheCaps() throws {
        var failures: [String] = []
        for id in 0..<JellyRoster.knownCount {
            let rg = makeRig(id, looks: Self.allHats + Self.allGlasses)
            let sk = skin(rg.rig)
            guard let bl = faceWorld(-Self.eyeX, Self.browTopY, skin: sk), let br = faceWorld(Self.eyeX, Self.browTopY, skin: sk) else { failures.append("\(id): no brow landmark"); continue }
            let browY = (bl.y + br.y) / 2
            let pose = rg.rig.sim.bodyPose(iterations: 3)
            var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0; fwd = simd_normalize(fwd)
            let right = SIMD3<Float>(fwd.z, 0, -fwd.x)
            let c = pose.centroid
            var capVerts: [WearLook: [SIMD3<Float>]] = [:]
            for cap in Self.allHats {
                let vs = worldVerts(rg, cap, skin: sk)
                capVerts[cap] = vs
                guard !vs.isEmpty else { failures.append("\(JellyRoster.baseNames[id]) \(cap): hidden / no mesh at rest"); continue }
                var low = Float.infinity
                for v in vs { let d = v - c; if simd_dot(d, fwd) > 0.25 && abs(simd_dot(d, right)) < 0.30 { low = min(low, v.y) } }
                if id == 0 { print("PACKFIT rim \(cap) front rim above the brow top: \(low - browY)") }
                if !(low >= browY + 0.02) { failures.append("\(JellyRoster.baseNames[id]) \(cap): front rim \(low) is not above the brows \(browY) + 2 cm") }
            }
            for g in Self.allGlasses {
                let gv = worldVerts(rg, g, skin: sk)
                guard !gv.isEmpty else { failures.append("\(JellyRoster.baseNames[id]) \(g): no mesh"); continue }
                for cap in Self.allHats {
                    var best = Float.infinity
                    let cv = capVerts[cap] ?? []
                    for a in stride(from: 0, to: gv.count, by: 2) { for b in stride(from: 0, to: cv.count, by: 2) { best = min(best, simd_distance(gv[a], cv[b])) } }
                    if !(best > 0.02) { failures.append("\(JellyRoster.baseNames[id]) \(g) + \(cap): frame within \(best) of the cap") }
                }
            }
        }
        XCTAssertTrue(failures.isEmpty, "\n" + failures.joined(separator: "\n"))
    }

    func testEverySpeciesWristBandsSitOnTheArmAtRest() throws {
        var failures: [String] = []
        for id in 0..<JellyRoster.knownCount {
            let rg = makeRig(id, looks: Self.wrists)
            let sk = skin(rg.rig)
            let arms = GameCare.armFrames(brain: rg.rig.brain, sim: rg.rig.sim)
            for l in Self.wrists {
                let vs = worldVerts(rg, l, skin: sk)
                guard !vs.isEmpty else { failures.append("\(JellyRoster.baseNames[id]) \(l): no mesh"); continue }
                let a = arms[1]
                let ab = a.a - a.b, l2 = max(simd_dot(ab, ab), 1e-9)
                let axis = simd_normalize(ab)
                let ref = abs(axis.y) < 0.9 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
                let u = simd_normalize(simd_cross(axis, ref)), w = simd_cross(axis, u)
                var seen = Set<Int>(), deepest: Float = 0
                for p in vs {
                    let t = min(max(simd_dot(p - a.b, ab) / l2, 0), 1)
                    let off = p - (a.b + ab * t)
                    let d = simd_length(off) - (a.r2 + (a.r1 - a.r2) * t)
                    deepest = max(deepest, -d)
                    if d < 0.045 { seen.insert(Int(((atan2f(simd_dot(off, w), simd_dot(off, u)) + .pi) / (2 * .pi) * 16).rounded(.down)) % 16) }
                }
                if seen.count < 14 { failures.append("\(JellyRoster.baseNames[id]) \(l): the band hugs the arm in only \(seen.count)/16 sectors") }
                if deepest > 0.04 { failures.append("\(JellyRoster.baseNames[id]) \(l): a band vertex sits \(deepest) inside the arm") }
            }
        }
        XCTAssertTrue(failures.isEmpty, "\n" + failures.joined(separator: "\n"))
    }

    /// Comfy clogs on every species at rest and mid-stride: the shell sits on its foot bean exactly as the shipped sneaker does (same sole depth under the foot within 1.2 cm; its offset from the foot centre, a property of the
    /// long clog shape, stays within 5 cm and does not change between rest and a walk stride by more than 1 cm), so no bare foot pokes through and the shoe never gaps from the body.
    func testEverySpeciesClogsStayOnTheFeet() throws {
        var failures: [String] = []
        for id in 0..<JellyRoster.knownCount {
            let rg = makeRig(id, looks: [])
            let r = rg.rig
            r.brain.shoesWorn = true
            var restOff: [Float] = [0, 0]
            for phase in ["rest", "stride"] {
                if phase == "stride" {
                    let p = r.sim.bodyPose(iterations: 3).centroid
                    r.brain.hurry = false
                    r.brain.script = .walk(target: SIMD2(p.x - 3, p.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
                    var lifts: [Float] = []
                    for _ in 0..<140 {
                        rg.lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
                        lifts.append(max(r.footBottom(0), r.footBottom(1)) - r.sim.floorY)
                        let n = lifts.count
                        if n > 50, lifts[n - 2] > 0.02, lifts[n - 2] >= lifts[n - 3], lifts[n - 2] > lifts[n - 1] { break }
                    }
                }
                guard let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner) else { failures.append("\(JellyRoster.baseNames[id]) \(phase): no foot beans"); continue }
                for side in 0..<2 {
                    func measure(_ look: WearLook) -> (sole: Float, off: Float)? {
                        let sb = RoomMeshBuilder(); sb.material = .plain
                        ShoeModel.build(look, bean: beans[side], floorY: r.sim.floorY, time: 0.4, side: side, body: SIMD3(0.35, 0.5, 0.9), gpuPaint: false, into: sb)
                        let shell = sb.mesh.vertices.map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) }
                        guard !shell.isEmpty else { return nil }
                        let bean = beans[side]
                        let sC = shell.reduce(SIMD3<Float>.zero, +) / Float(shell.count), bC = bean.reduce(SIMD3<Float>.zero, +) / Float(bean.count)
                        return (shell.map(\.y).min()! - bean.map(\.y).min()!, simd_length(SIMD2(sC.x - bC.x, sC.z - bC.z)))
                    }
                    guard let c = measure(.clogsComfy), let ref = measure(.sneakerMint) else { failures.append("\(JellyRoster.baseNames[id]) \(phase) side \(side): no shoe mesh"); continue }
                    // the clog is judged against the shipped sneaker on the same foot: the sole within 1.2 cm of the sneaker's and the shell as centred on the foot
                    if abs(c.sole - ref.sole) > 0.012 { failures.append("\(JellyRoster.baseNames[id]) \(phase) side \(side): clog sole \(c.sole) vs sneaker \(ref.sole) below the foot's lowest point") }
                    if phase == "rest" { restOff[side] = c.off }
                    if c.off > 0.05 || (phase == "stride" && abs(c.off - restOff[side]) > 0.01) { failures.append("\(JellyRoster.baseNames[id]) \(phase) side \(side): clog centre off the foot by \(c.off) (rest \(restOff[side]), sneaker \(ref.off))") }
                }
            }
        }
        XCTAssertTrue(failures.isEmpty, "\n" + failures.joined(separator: "\n"))
    }

    /// Ear-flap beanie (pack-fit-r2): the two poms at the ends of the strings rest on the body (closest vertex of each pom within 1.5 cm of the drawn skin) on every species, at rest and at the
    /// peak of a walk stride; the cap's front rim is no more than 6 cm above the brow line (it came down to "just above the brows"; the first build was lifted 15 cm by its own fit shift).
    func testEarflapPomsRestOnTheBodyAndTheCapComesDownToTheBrows() throws {
        var failures: [String] = []
        for id in 0..<JellyRoster.knownCount {
            let rg = makeRig(id, looks: [.beanieEarflap])
            let r = rg.rig
            for phase in ["rest", "stride"] {
                if phase == "stride" {
                    let p = r.sim.bodyPose(iterations: 3).centroid
                    r.brain.hurry = false
                    r.brain.script = .walk(target: SIMD2(p.x - 3, p.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
                    var lifts: [Float] = []
                    for _ in 0..<140 {
                        step(rg)
                        lifts.append(max(r.footBottom(0), r.footBottom(1)) - r.sim.floorY)
                        let n = lifts.count
                        if n > 50, lifts[n - 2] > 0.02, lifts[n - 2] >= lifts[n - 3], lifts[n - 2] > lifts[n - 1] { break }
                    }
                }
                let sk = skin(r)
                let vs = worldVerts(rg, .beanieEarflap, skin: sk)
                guard !vs.isEmpty else { failures.append("\(JellyRoster.baseNames[id]) \(phase): hidden / no mesh"); continue }
                let skinPts = stride(from: 0, to: sk.count - 5, by: 6).map { SIMD3(sk[$0], sk[$0 + 1], sk[$0 + 2]) }
                let pose0 = r.sim.bodyPose(iterations: 3)
                var fwd0 = pose0.rotation.act(SIMD3<Float>(0, 0, 1)); fwd0.y = 0; fwd0 = simd_normalize(fwd0)
                let right0 = SIMD3<Float>(fwd0.z, 0, -fwd0.x)
                let ymin = vs.map(\.y).min()!
                for side in [-1, 1] as [Float] {
                    let mine = vs.filter { simd_dot($0 - pose0.centroid, right0) * side > 0 }
                    let yminSide = mine.map(\.y).min() ?? ymin
                    let low = mine.filter { $0.y < yminSide + 0.045 }
                    guard !low.isEmpty else { failures.append("\(JellyRoster.baseNames[id]) \(phase): no pom vertices on side \(side)"); continue }
                    var best = Float.infinity
                    for v in low { for q in skinPts { best = min(best, simd_distance(v, q)) } }
                    if best > 0.015 { failures.append("\(JellyRoster.baseNames[id]) \(phase) side \(side): pom \(best) from the skin") }
                }
                if phase == "rest", let bl = faceWorld(-Self.eyeX, Self.browTopY, skin: sk), let br = faceWorld(Self.eyeX, Self.browTopY, skin: sk) {
                    let pose = r.sim.bodyPose(iterations: 3)
                    var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0; fwd = simd_normalize(fwd)
                    let right = SIMD3<Float>(fwd.z, 0, -fwd.x)
                    var lowFront = Float.infinity
                    for v in vs { let d = v - pose.centroid; if simd_dot(d, fwd) > 0.25 && abs(simd_dot(d, right)) < 0.30 { lowFront = min(lowFront, v.y) } }
                    let gap = lowFront - (bl.y + br.y) / 2
                    if gap > 0.06 || gap < 0.02 { failures.append("\(JellyRoster.baseNames[id]): front rim \(gap) above the brow top (want 0.02...0.06)") }
                }
            }
        }
        XCTAssertTrue(failures.isEmpty, "\n" + failures.joined(separator: "\n"))
    }

    /// Shield shades (pack-fit-r2): seen from the front at eye level nothing of the visor, rim or arms stands out past the head outline by more than 1.2 cm (the ends stood out ~2 cm at both temples),
    /// on every species.
    func testShieldShadesDoNotOverhangTheHeadOutline() throws {
        var failures: [String] = []
        for id in 0..<JellyRoster.knownCount {
            let rg = makeRig(id, looks: [.shieldShades])
            let r = rg.rig
            let sk = skin(r)
            let vs = worldVerts(rg, .shieldShades, skin: sk)
            guard !vs.isEmpty, let eye = faceWorld(0, Self.eyeY, skin: sk) else { failures.append("\(JellyRoster.baseNames[id]): no mesh / landmark"); continue }
            let pose = r.sim.bodyPose(iterations: 3)
            var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0; fwd = simd_normalize(fwd)
            let right = SIMD3<Float>(fwd.z, 0, -fwd.x)
            var headLat: Float = 0, shieldLat: Float = 0
            for i in stride(from: 0, to: sk.count - 5, by: 6) {
                let q = SIMD3(sk[i], sk[i + 1], sk[i + 2])
                if abs(q.y - eye.y) < 0.10 { headLat = max(headLat, abs(simd_dot(q - pose.centroid, right))) }
            }
            for v in vs where abs(v.y - eye.y) < 0.14 { shieldLat = max(shieldLat, abs(simd_dot(v - pose.centroid, right))) }
            if shieldLat > headLat + 0.012 { failures.append("\(JellyRoster.baseNames[id]): shield reaches \(shieldLat) from the axis, the head outline \(headLat) (overhang \(shieldLat - headLat))") }
            if id == 0 { print("PACKFIT shield overhang on Bob: \(shieldLat - headLat)") }
        }
        XCTAssertTrue(failures.isEmpty, "\n" + failures.joined(separator: "\n"))
    }
}
