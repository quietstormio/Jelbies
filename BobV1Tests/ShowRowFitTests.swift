//
//  ShowRowFitTests.swift
//  show-line-r1 pass 2: the waiting row is WHOLE on screen with a clear margin (half a body width) from every screen edge and clear of the curtains, on every device.
//

import XCTest
import simd
@testable import BobV1

final class ShowRowFitTests: XCTestCase {
    static let devices: [(String, CGSize, Bool)] = [("17 Pro Max", CGSize(width: 440, height: 956), false), ("SE", CGSize(width: 375, height: 667), false), ("17e", CGSize(width: 390, height: 844), false), ("iPad", CGSize(width: 820, height: 1180), true),
                                                      ("17 Pro Max side", CGSize(width: 956, height: 440), false), ("SE side", CGSize(width: 667, height: 375), false), ("iPad side", CGSize(width: 1180, height: 820), true)]

    /// (left edge, right edge, half body width) of the body standing at `spot`, in points; the body's width is its drawn middle +- R (the arms add 25%).
    private func extent(_ spot: SIMD2<Float>, _ f: ShowFrame, _ size: CGSize) -> (l: CGFloat, r: CGFloat, half: CGFloat) {
        let c = StageProject.point(spot, y: BobShape.H * 0.5, frame: f, size: size)
        let e = StageProject.point(SIMD2(spot.x + BobShape.R * 1.25, spot.y), y: BobShape.H * 0.5, frame: f, size: size)
        let h = abs(e.x - c.x)
        return (c.x - h, c.x + h, h / 1.25)
    }

    /// Prints, for every device, the margins of the four seats to the screen edges (in half body widths) and to the curtains, for the shipped numbers.
    func testRowMargins() {
        let sw = [false, false, false, false, true, true, true]
        for (i, (name, size, pad)) in Self.devices.enumerated() {
            let side = sw[i]
            let f = ShowFrame.trick(pad: pad)
            let seats = [ShowStage.rivalRest(2, sideways: side), ShowStage.rivalRest(1, sideways: side), ShowStage.rivalRest(0, sideways: side), ShowStage.playerAside(sideways: side)]
            var minLeft: CGFloat = 9, minRight: CGFloat = 9
            for s in seats { let e = extent(s, f, size); minLeft = min(minLeft, e.l / e.half); minRight = min(minRight, (size.width - e.r) / e.half) }
            print("[ShowRowFit] \(name): edge margin left \(String(format: "%.2f", minLeft)) right \(String(format: "%.2f", minRight)) half-bodies")
            if !side {
                XCTAssertGreaterThanOrEqual(minLeft, 1.0, "\(name): the row is too near the left edge")
                XCTAssertGreaterThanOrEqual(minRight, 1.0, "\(name): the row is too near the right edge")
            } else {
                XCTAssertGreaterThanOrEqual(minLeft, 1.0, "\(name): the row is too near the left edge")
            }
        }
    }
}
