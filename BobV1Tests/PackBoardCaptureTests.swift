//
//  PackBoardCaptureTests.swift
//  Capture aid (skipped unless PACK_BOARD_DIR is set): one board of every pack piece's tile picture in its disc, and how much of the disc each one fills.
//

import XCTest
import SwiftUI
@testable import BobV1

@MainActor
final class PackBoardCaptureTests: XCTestCase {
    func testBoard() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PACK_BOARD_DIR"] ?? env["TEST_RUNNER_PACK_BOARD_DIR"], !dir.isEmpty else { throw XCTSkip("capture runs only") }
        let name = env["PACK_BOARD_NAME"] ?? env["TEST_RUNNER_PACK_BOARD_NAME"] ?? "board"
        let looks = Packs.all.flatMap(\.clothing)
        XCTAssertEqual(looks.count, 27)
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
}
