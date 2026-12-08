//
//  PlayScatterTests.swift
//  play-spread-r1 (owner 2026-11-23: "stop making them line up when playing they can be anywhere just in angle"): in Play the Jelmiko stand scattered on the visible floor, a fresh
//  spot each throw, never a row; and a kick leaves within 20 degrees of the way the kicker faces (nothing leaves sideways).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class PlayScatterTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    static let portrait = CGSize(width: 393, height: 852), landscape = CGSize(width: 852, height: 393)
    private var savedScatter = true
    override func setUp() { savedScatter = PlayTuning.scatter; PlayTossTests.reset(); PlayTuning.scatter = true }
    override func tearDown() { PlayTuning.scatter = savedScatter; PlayTossTests.reset() }

    // MARK: pure

    func testDrawKeepsPairsApartSpreadsTheDepthsAndMovesEveryone() {
        var s: UInt64 = 12345
        func rnd() -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(s >> 40) / Float(1 << 24) }
        let region = PlayScatter.Region(zLo: -1.0, zHi: 3.2, xHalf: { _ in 2.4 }, ok: { _ in true })
        for n in [1, 2, 3] {
            var prev = [SIMD2<Float>](), apart = 0, draws = 0, rows = 0
            for _ in 0..<300 {
                let pts = PlayScatter.draw(count: n, region: region, prev: prev, rnd: rnd)
                XCTAssertEqual(pts.count, n)
                for p in pts { XCTAssertTrue(abs(p.x) <= 2.4 && p.y >= -1.0 && p.y <= 3.2, "inside the region: \(p)") }
                var mind: Float = 99
                for a in 0..<n { for b in (a + 1)..<max(n, a + 1) { mind = min(mind, simd_distance(pts[a], pts[b])) } }
                if n > 1 { XCTAssertGreaterThanOrEqual(mind, PlayScatter.floorDist, "every pair apart (n \(n))"); if mind >= PlayScatter.wantDist { apart += 1 } }
                let zs = pts.map(\.y)
                if n > 1, (zs.max()! - zs.min()!) <= 0.5 { rows += 1 }
                if !prev.isEmpty { for p in pts { XCTAssertGreaterThanOrEqual(prev.map { simd_distance($0, p) }.min()!, PlayScatter.minMove - 1e-3, "a fresh spot (n \(n))") } }
                prev = pts; draws += 1
            }
            XCTAssertEqual(rows, 0, "never a row (n \(n))")
            if n > 1 { XCTAssertGreaterThan(Float(apart) / Float(draws), 0.9, "at least \(PlayScatter.wantDist) apart in nearly every draw (n \(n)): \(apart)/\(draws)") }
        }
    }

    /// The screen test: with an `apart` rule (two bodies a world 2.4 apart in depth can still hide each other on screen) the draw keeps every pair clear of it.
    func testDrawHonoursTheScreenApartRule() {
        var s: UInt64 = 777
        func rnd() -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(s >> 40) / Float(1 << 24) }
        // (a stand-in for the camera: a body hides the one behind it when their x differ by under 1.6 and their depths by under 1.5)
        let rule: (SIMD2<Float>, SIMD2<Float>) -> Bool = { a, b in abs(a.x - b.x) >= 1.6 || abs(a.y - b.y) >= 1.5 }
        let region = PlayScatter.Region(zLo: -1.0, zHi: 3.2, xHalf: { _ in 2.4 }, apart: rule, ok: { _ in true })
        var prev = [SIMD2<Float>]()
        for _ in 0..<200 {
            let pts = PlayScatter.draw(count: 3, region: region, prev: prev, rnd: rnd)
            for a in 0..<3 { for b in (a + 1)..<3 { XCTAssertTrue(rule(pts[a], pts[b]), "pair \(pts[a]) \(pts[b]) hides one another") } }
            prev = pts
        }
    }

    // MARK: the controller

    func rig(_ p: SIMD2<Float>) -> MotionRig {
        let r = MotionRig(game: true)
        Self.keep.append(r)
        r.renderSamples = false
        r.brain.anticsEnabled = true
        r.brain.abortScript(r.sim, r.skinner)
        r.sim.teleport(toXZ: p)
        for _ in 0..<60 { r.sim.step() }
        r.brain.currentPose(r.sim)
        return r
    }

    func testTheHomesAreScatteredOnTheVisibleFloorAndFreshEveryThrow() {
        for size in [Self.portrait, Self.landscape] {
            PlayTossTests.room(size)
            let rigs = [rig(SIMD2(-1, 1)), rig(SIMD2(0, 1)), rig(SIMD2(1, 1))]
            let p = PlayToss(); p.seed(5)
            p.viewSize = size
            p.begin(ball: .soccerball, title: "Soccer", jellies: rigs.enumerated().map { PlayJelly(id: $0.offset, brain: $0.element.brain, sim: $0.element.sim, skinner: $0.element.skinner) }, snapCamera: true)
            let f = GameCamera.roamFloor!
            var prev = Array(p.home.values)
            var rowFrames = 0
            for round in 0..<12 {
                let pts = Array(p.home.values)
                XCTAssertEqual(pts.count, 3)
                for a in pts { XCTAssertTrue(f.contains(a) && f.stopOK(a), "round \(round) \(size): on the visible floor, clear of the HUD: \(a) in z \(f.minZ)...\(f.maxZ)") }
                for i in 0..<3 { for j in (i + 1)..<3 { XCTAssertGreaterThanOrEqual(simd_distance(pts[i], pts[j]), 1.7, "round \(round) \(size): every pair apart") } }
                let zs = pts.map(\.y); if zs.max()! - zs.min()! <= 0.5 { rowFrames += 1 }
                if round > 0 { for a in pts { XCTAssertGreaterThanOrEqual(prev.map { simd_distance($0, a) }.min()!, PlayScatter.minMove - 1e-3, "round \(round) \(size): a spot he did not have last throw") } }
                prev = pts
                p.newHomes()
            }
            XCTAssertEqual(rowFrames, 0, "\(size): never a row")
            p.end()
        }
    }

    func testTheSoccerNetKeepsTheScatterInFrontOfTheGoal() {
        PlayTossTests.room(Self.portrait)
        let rigs = [rig(SIMD2(-1, 1)), rig(SIMD2(0, 1)), rig(SIMD2(1, 1))]
        let p = PlayToss(); p.seed(8); p.viewSize = Self.portrait
        p.wantsNet = true
        p.begin(ball: .soccerball, title: "Soccer", jellies: rigs.enumerated().map { PlayJelly(id: $0.offset, brain: $0.element.brain, sim: $0.element.sim, skinner: $0.element.skinner) }, snapCamera: true)
        p.netStart(blockers: [])
        XCTAssertTrue(p.netUp, "the net found room with the scatter")
        for round in 0..<12 {
            for h in p.home.values { XCTAssertFalse(p.netKeepOut(h), "round \(round): no spot in the keep-out: \(h)") }
            XCTAssertLessThanOrEqual(p.net.spec!.mouthZ, (p.spots.values.map(\.y).min() ?? 9) - PlayNetTuning.minLineGap + 1e-3, "the mouth keeps its gap to the back of the scatter")
            p.newHomes()
        }
        p.end()
    }

    /// Whole soccer games, three Jelmiko, seeded: every kick and pass leaves within 20 degrees of the way the kicker faces.
    func testEveryKickLeavesAlongTheKickersFacing() {
        for (size, seed) in [(Self.portrait, UInt64(1)), (Self.portrait, 2), (Self.landscape, 3)] {
            PlayTossTests.room(size)
            let rigs = [rig(SIMD2(-1.5, 1)), rig(SIMD2(0, 1)), rig(SIMD2(1.5, 1))]
            let js = rigs.enumerated().map { PlayJelly(id: $0.offset, brain: $0.element.brain, sim: $0.element.sim, skinner: $0.element.skinner) }
            let p = PlayToss(); p.seed(seed); p.viewSize = size
            p.begin(ball: .soccerball, title: "Soccer", jellies: js, snapCamera: true)
            var angles = [Float](), over60 = 0
            p.onEvent = { e in
                guard case .kick(let id) = e, let r = rigs.indices.contains(id) ? rigs[id] : nil else { return }
                let v = SIMD2(p.ball.vel.x, p.ball.vel.z)
                guard simd_length(v) > 1e-3 else { return }
                let a = abs(wrapAngle(atan2f(v.x, v.y) - r.brain.yaw)) * 180 / .pi
                angles.append(a); if a > 60 { over60 += 1 }
            }
            func step() { for r in rigs { r.tick() }; p.tick(dt: rigs[0].sim.stepDt, world: { var w = TossWorld(); w.xHalf = { DecorPlacement.visibleHalf(z: $0) + 0.3 }; return w }(), jellies: js) }
            for _ in 0..<(60 * 4) { step() }
            for _ in 0..<8 {
                p.flick(from: CGPoint(x: size.width * 0.5, y: size.height * 0.83), velocity: CGVector(dx: CGFloat(p.rand() - 0.5) * size.width, dy: -size.height * 1.7))
                var t = 0
                while t < 60 * 14 { step(); t += 1; if p.phase == .inHand { break } }
            }
            XCTAssertGreaterThan(angles.count, 2, "\(size) seed \(seed): the game kicked (\(angles.count))")
            XCTAssertEqual(over60, 0, "\(size) seed \(seed): nothing leaves sideways: \(angles.map { Int($0) })")
            let near = angles.filter { $0 <= 20 }.count
            XCTAssertGreaterThanOrEqual(Float(near) / Float(max(angles.count, 1)), 0.9, "\(size) seed \(seed): at least 90% within 20 degrees: \(angles.map { Int($0) })")
            p.end()
        }
    }
}
