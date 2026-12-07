//
//  PackTileGateCaptureTests.swift
//  Capture aid (skipped unless PACK_BOARD_DIR is set): every new piece's tile at 4x and 1x through PackArt, plus a labelled sheet; and candidate angles for one look (ANGLE_LOOK, ANGLE_LIST "yaw:pitch,...").
//

import XCTest
import SwiftUI
import CryptoKit
@testable import BobV1

@MainActor
final class PackTileGateCaptureTests: XCTestCase {
    private func dir() throws -> String {
        let env = ProcessInfo.processInfo.environment
        guard let d = env["PACK_BOARD_DIR"] ?? env["TEST_RUNNER_PACK_BOARD_DIR"], !d.isEmpty else { throw XCTSkip("capture runs only") }
        return d
    }
    private func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k] ?? ProcessInfo.processInfo.environment["TEST_RUNNER_" + k] }

    /// Tiles at 4x and 1x for TILE_LOOKS (default: all 51), a sheet <name>.png, and hashes.
    func testTiles() throws {
        let d = try dir()
        let name = env("PACK_BOARD_NAME") ?? "tiles"
        let wanted = (env("TILE_LOOKS") ?? "").split(separator: ",").map(String.init)
        let looks = Packs.all.flatMap(\.clothing).filter { wanted.isEmpty || wanted.contains($0.rawValue) }
        var hashes = ""
        var cells: [AnyView] = []
        for l in looks {
            guard let img = PackArt.image(l), let png = img.pngData() else { hashes += "\(l.rawValue) NONE\n"; continue }
            hashes += "\(l.rawValue) \(SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined().prefix(16))\n"
            if env("SAVE_TILES") != nil {
                let w = Int(img.size.width * img.scale) * 4, h = Int(img.size.height * img.scale) * 4
                let big = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; return f }()).image { _ in
                    UIColor(white: 0.18, alpha: 1).setFill(); UIRectFill(CGRect(x: 0, y: 0, width: w, height: h))
                    img.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
                }
                try big.pngData()?.write(to: URL(fileURLWithPath: "\(d)/tile4x_\(name)_\(l.rawValue).png"))
            }
            cells.append(AnyView(VStack(spacing: 4) {
                PackDiscArt(picture: img, size: 150)
                Text("\(l.rawValue)\n\(l.title)").font(.system(size: 12, weight: .bold)).multilineTextAlignment(.center).foregroundStyle(.white).frame(width: 190, height: 34)
            }.frame(width: 190)))
        }
        try hashes.write(toFile: "\(d)/hashes_\(name).txt", atomically: true, encoding: .utf8)
        let cols = 5, rows = (cells.count + cols - 1) / cols
        let board = VStack(spacing: 12) { ForEach(0..<rows, id: \.self) { r in HStack(spacing: 8) { ForEach(0..<cols, id: \.self) { c in if r * cols + c < cells.count { cells[r * cols + c] } else { Color.clear.frame(width: 190, height: 190) } } } } }
            .padding(20).background(Color(red: 0.17, green: 0.06, blue: 0.28))
        let r = ImageRenderer(content: board); r.scale = 1
        try XCTUnwrap(r.uiImage?.pngData()).write(to: URL(fileURLWithPath: "\(d)/\(name).png"))
    }

    /// Candidate angles for one look.
    func testAngles() throws {
        let d = try dir()
        let n = try XCTUnwrap(env("ANGLE_LOOK"))
        let list = (env("ANGLE_LIST") ?? "0.45:0.12").split(separator: ",").map { $0.split(separator: ":").compactMap { Float($0) } }
        let l = try XCTUnwrap(Packs.all.flatMap(\.clothing).first { $0.rawValue == n })
        let m = try XCTUnwrap(WearMeshes.restMesh(l))
        let cells = list.enumerated().map { (i, a) -> AnyView in
            let raw = StoreThumb.image("gate-cand-\(n)-\(i)", mesh: m, size: 360, yaw: a[0], pitch: a[1], tight: true)
            let img = raw.flatMap { PackArtFill.cut($0) ?? $0 }
            return AnyView(VStack(spacing: 4) { PackDiscArt(picture: img, size: 150); Text("\(a[0]) / \(a[1])").font(.system(size: 13, weight: .bold)).foregroundStyle(.white) }.frame(width: 170))
        }
        let cols = 6, rows = (cells.count + cols - 1) / cols
        let board = VStack(spacing: 10) { ForEach(0..<rows, id: \.self) { r in HStack(spacing: 8) { ForEach(0..<cols, id: \.self) { c in if r * cols + c < cells.count { cells[r * cols + c] } else { Color.clear.frame(width: 170, height: 170) } } } } }
            .padding(16).background(Color(red: 0.17, green: 0.06, blue: 0.28))
        let r = ImageRenderer(content: board); r.scale = 1
        try XCTUnwrap(r.uiImage?.pngData()).write(to: URL(fileURLWithPath: "\(d)/angles_\(n).png"))
    }
}
