//
//  PackBoardCaptureTests.swift
//  Capture aid (skipped unless PACK_BOARD_DIR is set): one board of every pack piece's tile picture in its disc, and how much of the disc each one fills.
//

import XCTest
import SwiftUI
import CryptoKit
@testable import BobV1

@MainActor
final class PackBoardCaptureTests: XCTestCase {
    func testBoard() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PACK_BOARD_DIR"] ?? env["TEST_RUNNER_PACK_BOARD_DIR"], !dir.isEmpty else { throw XCTSkip("capture runs only") }
        let name = env["PACK_BOARD_NAME"] ?? env["TEST_RUNNER_PACK_BOARD_NAME"] ?? "board"
        let looks = Packs.all.flatMap(\.clothing)
        XCTAssertEqual(looks.count, 51)
        var report = ""
        let cells = looks.map { l -> AnyView in
            let img = PackArt.image(l)
            if let img { report += "\(l.rawValue) \(PackArtFill.describe(img))\n" }
            return AnyView(VStack(spacing: 6) {
                PackDiscArt(picture: img, size: 132)
                Text(l.rawValue).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
            }.frame(width: 160))
        }
        let board = VStack(spacing: 14) {
            ForEach(0..<5, id: \.self) { r in HStack(spacing: 10) { ForEach(0..<5, id: \.self) { c in cells[r * 5 + c] } } }
        }.padding(20).background(Color(red: 0.17, green: 0.06, blue: 0.28))
        let r = ImageRenderer(content: board); r.scale = 1
        let png = try XCTUnwrap(r.uiImage?.pngData())
        try png.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
        try report.write(toFile: dir + "/\(name).txt", atomically: true, encoding: .utf8)
    }

    /// A hash of every pack piece's tile picture (PackArt.image), so a before / after run lists exactly which pictures changed. Writes <dir>/hashes_<name>.txt.
    func testPictureHashes() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PACK_BOARD_DIR"] ?? env["TEST_RUNNER_PACK_BOARD_DIR"], !dir.isEmpty else { throw XCTSkip("capture runs only") }
        let name = env["PACK_BOARD_NAME"] ?? env["TEST_RUNNER_PACK_BOARD_NAME"] ?? "board"
        var out = ""
        for l in Packs.all.flatMap(\.clothing) {
            guard let img = PackArt.image(l), let d = img.pngData() else { out += "\(l.rawValue) NO PICTURE\n"; continue }
            out += "\(l.rawValue) \(SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined().prefix(16)) \(PackArtFill.describe(img))\n"
        }
        try out.write(toFile: dir + "/hashes_\(name).txt", atomically: true, encoding: .utf8)
    }

    /// The tile pictures of chosen looks, enlarged 4x (nearest-neighbour is NOT used: plain bilinear) and written as tile4x_<look>.png in PACK_BOARD_DIR. TILE_LOOKS = comma list of look raw values.
    func testTilePictures4x() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PACK_BOARD_DIR"] ?? env["TEST_RUNNER_PACK_BOARD_DIR"], !dir.isEmpty else { throw XCTSkip("capture runs only") }
        let names = (env["TILE_LOOKS"] ?? env["TEST_RUNNER_TILE_LOOKS"] ?? "").split(separator: ",").map(String.init)
        for n in names {
            guard let l = WearGenerated.rows.map(\.look).first(where: { $0.rawValue == n }), let img = PackArt.image(l) else { XCTFail("no picture \(n)"); continue }
            let w = Int(img.size.width * img.scale) * 4, h = Int(img.size.height * img.scale) * 4
            let big = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; return f }()).image { _ in
                UIColor(white: 0.18, alpha: 1).setFill(); UIRectFill(CGRect(x: 0, y: 0, width: w, height: h))
                img.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            try XCTUnwrap(big.pngData()).write(to: URL(fileURLWithPath: "\(dir)/tile4x_\(n).png"))
            print("TILE4X \(n) \(w)x\(h) \(PackArtFill.describe(img))")
        }
    }

    /// The ski goggles' tile picture at a list of (yaw, pitch) candidates (GOGGLE_ANGLES = "0.5:0.5,0.5:0.7"), cut and drawn in their discs: <dir>/goggle_angles.png.
    func testGoggleAngles() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PACK_BOARD_DIR"] ?? env["TEST_RUNNER_PACK_BOARD_DIR"], !dir.isEmpty else { throw XCTSkip("capture runs only") }
        let list = (env["GOGGLE_ANGLES"] ?? env["TEST_RUNNER_GOGGLE_ANGLES"] ?? "0.45:0.12,0.5:0.5").split(separator: ",").map { $0.split(separator: ":").compactMap { Float($0) } }
        let m = try XCTUnwrap(WearMeshes.restMesh(.skiGoggles))
        var report = ""
        let cells = list.enumerated().map { (i, a) -> AnyView in
            let raw = StoreThumb.image("goggle-cand-\(i)", mesh: m, size: 360, yaw: a[0], pitch: a[1], tight: true)
            let img = raw.flatMap { PackArtFill.cut($0) ?? $0 }
            if let img { report += "yaw \(a[0]) pitch \(a[1]): \(PackArtFill.describe(img))\n" }
            return AnyView(VStack(spacing: 6) {
                PackDiscArt(picture: img, size: 132)
                Text("\(a[0]) / \(a[1])").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
            }.frame(width: 160))
        }
        let board = HStack(spacing: 10) { ForEach(0..<cells.count, id: \.self) { cells[$0] } }.padding(20).background(Color(red: 0.17, green: 0.06, blue: 0.28))
        let r = ImageRenderer(content: board); r.scale = 4
        try XCTUnwrap(r.uiImage?.pngData()).write(to: URL(fileURLWithPath: dir + "/goggle_angles.png"))
        try report.write(toFile: dir + "/goggle_angles.txt", atomically: true, encoding: .utf8)
    }
}
