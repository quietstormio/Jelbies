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

    /// Metrics of the row of four for one device and one frame: edge margins and the gap between neighbours (in half body widths), the hat tops (1.3 body heights up) as a share of the screen height,
    /// and the right edge as a share of the width.
    private func metrics(_ size: CGSize, _ pad: Bool, _ side: Bool, _ f: ShowFrame) -> (left: CGFloat, right: CGFloat, gap: CGFloat, hatTop: CGFloat, rightShare: CGFloat, feet: CGFloat) {
        let seats = [ShowStage.rivalRest(2, sideways: side), ShowStage.rivalRest(1, sideways: side), ShowStage.rivalRest(0, sideways: side), ShowStage.playerAside(sideways: side)]
        var left: CGFloat = 99, right: CGFloat = 99, gap: CGFloat = 99, hat: CGFloat = 99, rs: CGFloat = 0, feet: CGFloat = 0
        var prev: (c: CGFloat, half: CGFloat)?
        for s in seats {
            let e = extent(s, f, size)
            left = min(left, e.l / e.half); right = min(right, (size.width - e.r) / e.half); rs = max(rs, e.r / size.width)
            let cx = (e.l + e.r) / 2
            if let p = prev { gap = min(gap, (cx - p.c - 2 * e.half) / e.half) }          // (the bodies' own width 2 x half; the arms are not counted)
            prev = (cx, e.half)
            hat = min(hat, StageProject.point(s, y: BobShape.H * 1.3, frame: f, size: size).y / size.height)
            feet = max(feet, StageProject.point(s, y: 0, frame: f, size: size).y / size.height)
        }
        return (left, right, gap, hat, rs, feet)
    }

    /// Prints, for every device, the margins of the four seats to the screen edges, the gap between neighbours and the hat tops, for the shipped numbers; and checks them.
    func testRowMargins() {
        let sw = [false, false, false, false, true, true, true]
        let saved = GameCamera.aspect; defer { GameCamera.aspect = saved }
        for (i, (name, size, pad)) in Self.devices.enumerated() {
            let side = sw[i]
            GameCamera.aspect = Float(size.width / size.height)
            let f = ShowFrame.trick(pad: pad)
            let m = metrics(size, pad, side, f)
            print("[ShowRowFit] \(name): edge margin left \(String(format: "%.2f", m.left)) right \(String(format: "%.2f", m.right)) half-bodies, neighbour gap \(String(format: "%.2f", m.gap)), hat top at \(String(format: "%.3f", m.hatTop)) of the height, right edge \(String(format: "%.2f", m.rightShare)) of the width")
            XCTAssertGreaterThanOrEqual(m.left, 0.5, "\(name): the row is too near the left edge")
            if !side { XCTAssertGreaterThanOrEqual(m.right, 0.5, "\(name): the row is too near the right edge") }
            XCTAssertGreaterThanOrEqual(m.gap, 0.15, "\(name): two waiting bodies touch on the screen")
            if side {
                XCTAssertGreaterThanOrEqual(m.hatTop, 0.17, "\(name): a hat is under the top chrome (Home pill / title)")
                XCTAssertLessThanOrEqual(m.rightShare, pad ? 0.55 : 0.52, "\(name): the row is under the chrome column")
            } else if size.width / size.height > 0.52 && !pad {
                XCTAssertGreaterThanOrEqual(m.hatTop, 0.29, "\(name): the coach card covers the row")
                XCTAssertLessThan(m.feet, 0.46, "\(name): the row's feet are on the player strip")
            }
        }
    }

    /// A sweep of camera numbers (prints only) to pick the shipped ones.
    func testSweep() {
        let savedA = GameCamera.aspect, savedY = ShowStage.compactRowY, savedS = ShowStage.sideShift
        defer { GameCamera.aspect = savedA; ShowStage.compactRowY = savedY; ShowStage.sideShift = savedS }
        for shift in [Float(0.15), 0.4, 0.6] { ShowStage.sideShift = shift
            for (name, size, pad) in [("17PM side", CGSize(width: 956, height: 440), false), ("SE side", CGSize(width: 667, height: 375), false), ("iPad side", CGSize(width: 1180, height: 820), true)] {
                GameCamera.aspect = Float(size.width / size.height)
                for sy in [Float(0.54), 0.58, 0.62] { for fill in (pad ? [Float(0.29), 0.31, 0.33] : [Float(0.38), 0.41, 0.45]) {
                    var f = ShowFrame.trick(pad: pad); f.landScreenY = sy; f.landFill = fill
                    let m = metrics(size, pad, true, f)
                    print("[ShowSweep] shift \(shift) \(name) SY \(sy) fill \(fill): left \(String(format: "%.2f", m.left)) gap \(String(format: "%.2f", m.gap)) hat \(String(format: "%.3f", m.hatTop)) feet \(String(format: "%.2f", m.feet)) right \(String(format: "%.2f", m.rightShare))")
                } }
            }
        }
        ShowStage.sideShift = savedS
        GameCamera.aspect = 375.0 / 667.0
        for rowY in [Float(-1.2), -0.9, -0.6, -0.3] { ShowStage.compactRowY = rowY
            for sy in [Float(0.44), 0.46, 0.48, 0.50] {
                var f = ShowFrame.trick(pad: false); f.screenY = sy
                let size = CGSize(width: 375, height: 667)
                let m = metrics(size, false, false, f)
                let perf = StageProject.point(ShowStage.playerSpot, y: 0, frame: f, size: size).y / size.height
                let perfTop = StageProject.point(ShowStage.playerSpot, y: BobShape.H, frame: f, size: size).y / size.height
                print("[ShowSweep] SE portrait rowY \(rowY) SY \(sy): gap \(String(format: "%.2f", m.gap)) hat \(String(format: "%.3f", m.hatTop)) rowFeet \(String(format: "%.2f", m.feet)) performer feet \(String(format: "%.2f", perf)) top \(String(format: "%.2f", perfTop))")
            }
        }
    }
}
