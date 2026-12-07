//
//  PerfA26Tests.swift
//  Output-identical performance changes (sweep A2 / A6): the stage's pictures read back only the centred square (same pixels as the old full read-back +
//  crop), the selection outlines worked out on several threads (exactly the one-at-a-time points), and the song length taken from the opened player.
//

import XCTest
import Metal
import AVFoundation
import simd
@testable import BobV1

@MainActor
final class PerfA26Tests: XCTestCase {

    // MARK: A2 snapshot: the centred square

    /// The code as it was before: read the whole frame, make a W x H picture, crop it to the centred square.
    private func oldCrop(_ tex: MTLTexture, W: Int, H: Int, premultiplied: Bool) -> (CGImage, [UInt8], Int)? {
        var px = [UInt8](repeating: 0, count: W * H * 4)
        px.withUnsafeMutableBytes { tex.getBytes($0.baseAddress!, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0) }
        let side = min(W, H)
        let cs = CGColorSpaceCreateDeviceRGB()
        let alpha = premultiplied ? CGImageAlphaInfo.premultipliedFirst.rawValue : CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let full = px.withUnsafeMutableBytes({ p -> CGImage? in
                  CGContext(data: p.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs,
                            bitmapInfo: alpha | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage() }),
              let part = full.cropping(to: CGRect(x: (W - side) / 2, y: (H - side) / 2, width: side, height: side)) else { return nil }
        return (part, px, side)
    }

    /// The picture drawn into a fresh premultiplied context: its bytes.
    private func bytes(of img: CGImage) -> [UInt8] {
        let w = img.width, h = img.height
        var out = [UInt8](repeating: 0, count: w * h * 4)
        out.withUnsafeMutableBytes { p in
            let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return out
    }

    private func texture(_ dev: MTLDevice, W: Int, H: Int, seed: UInt64) -> MTLTexture {
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
        let t = dev.makeTexture(descriptor: td)!
        var s = seed
        var px = [UInt8](repeating: 0, count: W * H * 4)
        for y in 0..<H { for x in 0..<W {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            let r = UInt8(truncatingIfNeeded: s >> 33), g = UInt8(truncatingIfNeeded: s >> 41), b = UInt8(truncatingIfNeeded: s >> 49)
            let a: UInt8 = (x + y) % 7 == 0 ? 0 : UInt8(truncatingIfNeeded: s >> 25)     // a spread of alphas, some fully clear
            let o = (y * W + x) * 4
            // premultiplied-valid colour so both alpha modes see sane data (the comparison is byte-exact either way)
            px[o] = UInt8(Int(b) * Int(a) / 255); px[o + 1] = UInt8(Int(g) * Int(a) / 255); px[o + 2] = UInt8(Int(r) * Int(a) / 255); px[o + 3] = a
        } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: W * 4) }
        return t
    }

    func testSquareReadBackIsTheSamePixelsAsCrop() throws {
        let dev = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        // portrait, landscape, square, odd differences (the crop origin rounds down), a typical phone size
        for (W, H) in [(90, 130), (131, 90), (64, 64), (101, 64), (64, 101), (390, 844), (844, 390)] {
            let tex = texture(dev, W: W, H: H, seed: UInt64(W * 1000 + H))
            for premultiplied in [true, false] {
                let old = try XCTUnwrap(oldCrop(tex, W: W, H: H, premultiplied: premultiplied))
                let new = try XCTUnwrap(MelonController.centredSquare(of: tex, width: W, height: H, premultiplied: premultiplied))
                let tag = "\(W)x\(H) premultiplied=\(premultiplied)"
                XCTAssertEqual(new.0.width, old.0.width, tag); XCTAssertEqual(new.0.height, old.0.height, tag)
                XCTAssertEqual(new.0.alphaInfo, old.0.alphaInfo, tag); XCTAssertEqual(new.0.bitmapInfo, old.0.bitmapInfo, tag)
                XCTAssertTrue(bytes(of: new.0) == bytes(of: old.0), "the picture's pixels differ at \(tag)")
                // the kept side x side bytes are the same rows the feet scan used to read out of the full frame
                let side = old.2, x0 = (W - side) / 2, y0 = (H - side) / 2
                var same = true
                for y in 0..<side { for x in 0..<side { for k in 0..<4 where new.1[(y * side + x) * 4 + k] != old.1[((y0 + y) * W + x0 + x) * 4 + k] { same = false } } }
                XCTAssertTrue(same, "square bytes differ at \(tag)")
                // and the feet scan gives the same answer from either
                func low(_ f: (Int, Int) -> UInt8) -> Int {
                    var low = 0
                    for y in stride(from: side - 1, through: 0, by: -1) {
                        var hit = false
                        for x in stride(from: 0, to: side, by: 2) where f(x, y) > 40 { hit = true; break }
                        if hit { low = y; break }
                    }
                    return low
                }
                XCTAssertEqual(low { x, y in new.1[(y * side + x) * 4 + 3] }, low { x, y in old.1[((y0 + y) * W + x0 + x) * 4 + 3] }, tag)
            }
        }
    }

    // MARK: A2 outlines

    /// A fake skinned stream: an egg of n vertices (6 floats each), some behind the camera, with arbitrary deformation.
    private func stream(vertices n: Int, seed: UInt64, shift: Float) -> UnsafeMutablePointer<Float> {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: n * 6)
        var s = seed
        func rnd() -> Float { s = s &* 6364136223846793005 &+ 1442695040888963407; return Float(s >> 40) / Float(1 << 24) }
        for i in 0..<n {
            let a = rnd() * 2 * .pi, h = rnd()
            let r = 0.5 * sinf(h * .pi) * (1 + 0.3 * rnd())
            p[6 * i] = shift + r * cosf(a); p[6 * i + 1] = h * 1.4; p[6 * i + 2] = r * sinf(a)
            p[6 * i + 3] = 0; p[6 * i + 4] = 1; p[6 * i + 5] = 0
        }
        // a few vertices behind the camera (dropped by the projection)
        for i in stride(from: 0, to: n, by: 997) { p[6 * i + 2] = 40 }
        return p
    }

    /// The projection as it was (MelonController.screenPoints), for the reference.
    private func oldScreenPoints(_ d: UnsafePointer<Float>, _ n: Int, _ size: CGSize, _ vp: simd_float4x4) -> [CGPoint] {
        var out: [CGPoint] = []
        out.reserveCapacity(n)
        for i in 0..<n {
            let o = 6 * i
            let q = vp * SIMD4<Float>(d[o], d[o + 1], d[o + 2], 1)
            if q.w > 1e-4 { out.append(CGPoint(x: CGFloat(q.x / q.w * 0.5 + 0.5) * size.width, y: CGFloat(1 - (q.y / q.w * 0.5 + 0.5)) * size.height)) }
        }
        return out
    }

    func testConcurrentOutlinesAreExactlyTheSequentialOnes() {
        let n = 24195
        let size = CGSize(width: 390, height: 844)
        let view = M4.lookAt(eye: SIMD3(0, 1.2, 6), at: SIMD3(0, 0.7, 0), up: SIMD3(0, 1, 0))
        let vp = M4.mul(M4.perspective(fovy: 0.9, aspect: Float(size.width / size.height), near: 0.2, far: 60), view)
        let bufs = (0..<3).map { stream(vertices: n, seed: UInt64(11 + $0), shift: Float($0) * 0.8 - 0.8) }
        defer { bufs.forEach { $0.deallocate() } }
        for bodies in 1...3 {
            let list = (0..<bodies).map { SelectBlob(id: $0, name: "J\($0)") }
            let a = BlobSelect(), b = BlobSelect()
            a.setBlobs(list); b.setBlobs(list)
            a.pick(0); b.pick(0)          // (the highlight is up: publishing is on, also for one body)
            for round in 0..<3 {          // (the scratch lists are reused from the second round on)
                a.publish(viewProj: vp, size: size, points: { id in self.oldScreenPoints(bufs[id], n, size, vp) })
                b.publish(viewProj: vp, size: size, skins: { id in (UnsafePointer(bufs[id]), n) })
                XCTAssertEqual(Set(a.outlines.keys), Set(b.outlines.keys))
                for id in 0..<bodies {
                    let x = a.outlines[id] ?? [], y = b.outlines[id] ?? []
                    XCTAssertEqual(x.count, Silhouette.bins, "bodies=\(bodies) id=\(id)")
                    XCTAssertTrue(x == y, "outline differs: bodies=\(bodies) id=\(id) round=\(round)")      // CGPoint ==, every point, same order
                }
                bufs[0][0] += 0.01          // a changed stream next round
            }
        }
    }

    func testAMissingStreamGivesTheEmptyOutlineLikeBefore() {
        let size = CGSize(width: 390, height: 844)
        let vp = matrix_identity_float4x4
        let a = BlobSelect(), b = BlobSelect()
        let list = [SelectBlob(id: 0, name: "A"), SelectBlob(id: 1, name: "B")]
        a.setBlobs(list); b.setBlobs(list)
        a.publish(viewProj: vp, size: size, points: { _ in [] })
        b.publish(viewProj: vp, size: size, skins: { _ in nil })
        XCTAssertEqual(a.outlines.count, 2); XCTAssertEqual(b.outlines.count, 2)
        XCTAssertTrue(a.outlines == b.outlines)
    }

    // MARK: A6 song length

    /// `perform(.playTrack)` now keeps `p.duration` of the player it opened (after `prepareToPlay`, volume 0) as the song's length instead of opening a second one.
    func testOpenedPlayerDurationEqualsAFreshPlayersForEveryTrack() throws {
        var checked = 0
        for t in MusicTrack.allCases {
            guard let u = Bundle.main.url(forResource: t.rawValue, withExtension: "m4a") else { XCTFail("no file for \(t.rawValue)"); continue }
            let fresh = try AVAudioPlayer(contentsOf: u).duration
            let p = try AVAudioPlayer(contentsOf: u)
            p.volume = 0; p.prepareToPlay()
            XCTAssertEqual(p.duration, fresh, "\(t.rawValue)")          // exactly equal, not nearly
            XCTAssertGreaterThan(fresh, 1)
            checked += 1
        }
        XCTAssertEqual(checked, MusicTrack.allCases.count)
        XCTAssertGreaterThan(checked, 20)
    }
}
