//
//  ClothingProbeCaptureTests.swift  (clothing-probe-r1, MEASURE ONLY; inert unless CLOTHPROBE_CAPDIR is set: TEST_RUNNER_CLOTHPROBE_CAPDIR=<dir>)
//  Part C: real frames through the app's Metal path (MelonRenderer + RoomRenderer, the game's shoe mesh built the way GameCare.shoeFrame builds it: from the DRAWN skin buffer, gpuPaint on).
//  For a case "<look>:<move>" (move = walk | hop | idle | spin) it renders N consecutive frames at the room camera (the game's portrait camera) and at a close camera on the feet, three passes per frame:
//     A  body + shoes      B  shoes alone (body hidden)      C  neither (body hidden, no shoes)
//  silhouette S = pixels where B differs from C; visible V = pixels of S where A equals B (the shoe is not hidden by the body); frac = |V| / |S|.
//  A shoe that is drawn through / behind the body, vanishes for a frame, or z-fights shows as frac jumping between neighbouring frames while S barely changes.
//  Writes <dir>/<case>_<cam>.csv (per frame S, V, frac, flip), and a strip of the worst frames beside a good one (<case>_<cam>_worst.png).
//  Env: CLOTHPROBE_CAP="sneakerMint:walk,rainBoots:hop" CLOTHPROBE_CAPFRAMES=110 CLOTHPROBE_CAPPACE=60|30
//

import XCTest
import Metal
import simd
import UIKit
@testable import BobV1

@MainActor
final class ClothingProbeCaptureTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    nonisolated(unsafe) static var shared: [String: (MelonRenderer, MTLTexture)] = [:]
    static func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }

    struct Cam { var name: String; var w: Int; var h: Int }

    func renderer(_ r: MotionRig, w: Int, h: Int) throws -> (MelonRenderer, MTLTexture) {
        let key = "\(w)x\(h)"
        if let s = Self.shared[key] { return s }
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal") }
        guard let ren = MelonRenderer(device: device, colorPixelFormat: .bgra8Unorm, mesh: MotionRig.renderMesh, simEdges: r.sim.edges, particleCount: r.sim.n, game: true), ren.room != nil else { throw XCTSkip("no renderer") }
        ren.resize(width: w, height: h)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
        ren.roomCacheEnabled = false
        Self.shared[key] = (ren, device.makeTexture(descriptor: td)!)
        return Self.shared[key]!
    }

    func makeRig(look: WearLook, move: String) -> (SocialTests.Lab, MotionRig) {
        let lab = SocialTests.Lab(n: 1, positions: [SIMD2(0.2, 0.6)], quiet: true, seed: 3)
        SocialTests.keep.append(lab)
        let r = lab.rigs[0]
        r.skinner.autoBlink = false; r.brain.feature = .none
        r.brain.autonomy = false; r.brain.expr.enabled = false
        r.brain.shoesWorn = true; r.skinner.legBlendShoes = true
        for _ in 0..<40 { lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
        switch move {
        case "walk": r.brain.request(.goTo(SIMD2(r.root.x + 4, r.root.y + 0.3)))
        case "hop": r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim)
        case "spin": r.brain.idleForced = true; _ = r.brain.idleStart(.tail, r.sim)
        case "sit": r.brain.idleForced = true; _ = r.brain.idleStart(.sit, r.sim)
        case "flip": r.brain.startFlip(sim: r.sim)
        case "cork": r.brain.idleForced = true; _ = r.brain.idleStart(.corkscrew, r.sim)
        default: break
        }
        return (lab, r)
    }

    func facing(_ r: MotionRig) -> (c: SIMD3<Float>, fwd: SIMD3<Float>) {
        let pose = r.sim.bodyPose(iterations: 3)
        var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0
        if simd_length(fwd) < 0.2 { fwd = SIMD3(0, 0, 1) }
        return (pose.centroid, simd_normalize(fwd))
    }

    func pass(_ r: MotionRig, look: WearLook, ren: MelonRenderer, target: MTLTexture, cam: CameraState, w: Int, h: Int, shoes: Bool, bodyHidden: Bool) -> [UInt8] {
        ren.dayHourOverride = 12
        let light = GameCamera.light(centroids: [r.sim.centroid()])
        ren.beginFrame()
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: ren.dynPointer)
        ren.setHidden(bodyHidden, body: 0)
        ren.room!.setWear(opaque: RoomMesh(), translucent: RoomMesh(), bounds: [])
        ren.room!.setMasks(opaque: RoomMesh(), translucent: RoomMesh())
        let sb = RoomMeshBuilder(); sb.material = .plain
        if shoes, let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: UnsafePointer(ren.dynPointer)) {
            for s in 0..<2 { ShoeModel.buildShell(look, bean: beans[s], floorY: r.sim.floorY, body: JellyRoster.palette(0)?.flesh ?? SIMD3(0.35, 0.5, 0.9), time: 0.4, gpuPaint: true, side: s, into: sb) }
        }
        ren.room!.setShoes(sb.mesh)
        var fp = FrameParams()
        fp.shape = SIMD4<Float>(Shape.T, Shape.Ro, Shape.skin, Shape.pale)
        fp.exposure = 1; fp.meshAlpha = 0
        let pal = JellyRoster.palette(0) ?? PaletteKey.blue.palette
        fp.bg = pal.matte ? melonCreamLinear : melonBackgroundLinear
        ren.setUniforms(camera: cam, light: light, palette: pal, params: fp, viewSize: SIMD2<Float>(Float(w), Float(h)))
        let cmd = ren.queue.makeCommandBuffer()!
        ren.draw(to: target, commandBuffer: cmd, showMesh: false)
        cmd.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0) }
        ren.setHidden(false, body: 0)
        return px
    }

    static func image(_ px: [UInt8], w: Int, h: Int) -> UIImage? { LockImage(w: w, h: h, bgra: px).uiImage() }

    func testShoeFrames() throws {
        guard let dir = Self.env("CLOTHPROBE_CAPDIR") else { throw XCTSkip("CLOTHPROBE_CAPDIR not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let cases = (Self.env("CLOTHPROBE_CAP") ?? "sneakerMint:walk,rainBoots:walk,sneakerMint:hop,clogsComfy:hop").split(separator: ",").map(String.init)
        let N = Int(Self.env("CLOTHPROBE_CAPFRAMES") ?? "") ?? 110
        let p30 = Self.env("CLOTHPROBE_CAPPACE") == "30"
        for cs in cases {
            let parts = cs.split(separator: ":").map(String.init)
            guard parts.count == 2, let look = WearLook.shoes.first(where: { $0.rawValue == parts[0] }) else { continue }
            for camName in ["room", "close", "low"] {
                let (lab, r) = makeRig(look: look, move: parts[1])
                Self.keep.append(lab)
                let air = parts[1] == "flip" || parts[1] == "cork"
                let (w, h) = camName == "room" ? (360, 780) : (480, 480)
                let (ren, target) = try renderer(r, w: w, h: h)
                var rows = ["frame,S,V,frac,dFrac,dS_rel,stepped"], fr: [Float] = [], areas: [Int] = [], keep: [(Int, [UInt8], [UInt8])] = []
                for f in 0..<N {
                    let steps = p30 ? 2 : 1
                    for _ in 0..<steps { lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
                    let (c, fwd) = facing(r)
                    let cam: CameraState
                    switch camName {
                    case "room": cam = GameCamera.camera(aspect: Float(w) / Float(h))
                    case "close" where air: cam = WearSweepR1Tests.lookCamera(target: c, dir: simd_normalize(SIMD3(fwd.x * 0.8 + fwd.z * 0.6, 0, fwd.z * 0.8 - fwd.x * 0.6)), dist: 3.4, aspect: 1, lift: 0.3)
                    case "low" where air: cam = WearSweepR1Tests.lookCamera(target: c, dir: fwd, dist: 3.4, aspect: 1, lift: 0.02)
                    case "close": cam = WearSweepR1Tests.lookCamera(target: SIMD3(c.x, r.sim.floorY + 0.12, c.z), dir: simd_normalize(SIMD3(fwd.x * 0.8 + fwd.z * 0.6, 0, fwd.z * 0.8 - fwd.x * 0.6)), dist: 1.9, aspect: 1, lift: 0.35)
                    default: cam = WearSweepR1Tests.lookCamera(target: SIMD3(c.x, r.sim.floorY + 0.05, c.z), dir: fwd, dist: 1.9, aspect: 1, lift: 0.02)
                    }
                    let A = pass(r, look: look, ren: ren, target: target, cam: cam, w: w, h: h, shoes: true, bodyHidden: false)
                    let B = pass(r, look: look, ren: ren, target: target, cam: cam, w: w, h: h, shoes: true, bodyHidden: true)
                    let C = pass(r, look: look, ren: ren, target: target, cam: cam, w: w, h: h, shoes: false, bodyHidden: true)
                    var S = 0, V = 0
                    for i in stride(from: 0, to: w * h * 4, by: 4) {
                        let dBC = abs(Int(B[i]) - Int(C[i])) + abs(Int(B[i + 1]) - Int(C[i + 1])) + abs(Int(B[i + 2]) - Int(C[i + 2]))
                        if dBC > 24 {
                            S += 1
                            let dAB = abs(Int(A[i]) - Int(B[i])) + abs(Int(A[i + 1]) - Int(B[i + 1])) + abs(Int(A[i + 2]) - Int(B[i + 2]))
                            if dAB < 24 { V += 1 }
                        }
                    }
                    let frac = S > 0 ? Float(V) / Float(S) : 1
                    let dF = f > 0 ? frac - fr[f - 1] : 0
                    let dS = f > 0 && areas[f - 1] > 0 ? Float(abs(S - areas[f - 1])) / Float(areas[f - 1]) : 0
                    fr.append(frac); areas.append(S)
                    rows.append(String(format: "%d,%d,%d,%.4f,%.4f,%.4f,%d", f, S, V, frac, dF, dS, 1))
                    keep.append((f, A, []))
                }
                try rows.joined(separator: "\n").write(toFile: "\(dir)/\(parts[0])_\(parts[1])_\(camName).csv", atomically: true, encoding: .utf8)
                // the frames with the largest jump of the visible fraction, beside the frame before and a quiet one
                let order = fr.indices.dropFirst().sorted { abs(fr[$0] - fr[$0 - 1]) > abs(fr[$1] - fr[$1 - 1]) }
                if let worst = order.first, abs(fr[worst] - fr[worst - 1]) > 0.04 {
                    let got = keep.filter { $0.0 == worst || $0.0 == worst - 1 }
                    print("CLOTHPROBE CAP \(cs) \(camName) worst frac jump at frame \(worst): \(fr[worst - 1]) -> \(fr[worst]) (frames kept \(got.map { $0.0 }))")
                }
                let jumpFrames = order.filter { abs(fr[$0] - fr[$0 - 1]) > 0.08 }.count
                print("CLOTHPROBE CAP \(cs) \(camName): frames \(N), min visible fraction \(fr.min() ?? 1), mean \(fr.reduce(0, +) / Float(max(fr.count, 1))), jumps>0.08: \(jumpFrames), S range \(areas.min() ?? 0)...\(areas.max() ?? 0)")
                // save: frame 0, the worst jump pair, and a mid frame, full A images (the owner-visible pass)
                var save = Set([0, N / 2]); if let wst = order.first { save.insert(wst); save.insert(wst - 1) }
                for (f, A, _) in keep where save.contains(f) {
                    if let img = Self.image(A, w: w, h: h) { try? img.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/\(parts[0])_\(parts[1])_\(camName)_f\(f).png")) }
                }
            }
        }
        print("CLOTHPROBE CAP DONE")
    }
}
