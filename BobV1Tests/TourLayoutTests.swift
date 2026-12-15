//
//  TourLayoutTests.swift
//  The tour card never reacts to the Jelmiko (owner 11-29): for every step on every device class and way up, the card's frame, scale, intro style and the hidden top row / heart are IDENTICAL whatever the
//  Jelmiko's rect is (a grid over the whole screen, under the card, and none). Plus the fixed limits: upright phone intro no lower than half the screen, the row always drawn; sideways intro pane no wider than
//  40 % of the width; iPad upright intro no lower than 45 % of the height.
//

import XCTest
import UIKit
@testable import BobV1

@MainActor
final class TourLayoutTests: XCTestCase {
    struct Dev { var name: String; var size: CGSize; var safe: UIEdgeInsets; var isPad: Bool }
    static let devices: [Dev] = [
        Dev(name: "SE upright", size: CGSize(width: 375, height: 667), safe: UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0), isPad: false),
        Dev(name: "SE sideways", size: CGSize(width: 667, height: 375), safe: .zero, isPad: false),
        Dev(name: "Pro Max upright", size: CGSize(width: 440, height: 956), safe: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0), isPad: false),
        Dev(name: "Pro Max sideways", size: CGSize(width: 956, height: 440), safe: UIEdgeInsets(top: 0, left: 62, bottom: 21, right: 62), isPad: false),
        Dev(name: "iPad mini upright", size: CGSize(width: 744, height: 1133), safe: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0), isPad: true),
        Dev(name: "iPad mini sideways", size: CGSize(width: 1133, height: 744), safe: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0), isPad: true),
        Dev(name: "iPad 13-inch upright", size: CGSize(width: 1032, height: 1376), safe: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0), isPad: true),
        Dev(name: "iPad 13-inch sideways", size: CGSize(width: 1376, height: 1032), safe: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0), isPad: true),
    ]
    static func padScale(_ d: Dev) -> CGFloat { d.isPad ? min(1.5, max(1, 1.25 + (min(d.size.width, d.size.height) - 744) / (1032 - 744) * 0.25)) : 1 }

    /// The fixed controls a step can point at, placed as the game places them.
    static func spots(_ d: Dev) -> [String: CoachSpot] {
        let w = d.size.width, h = d.size.height, s = d.safe
        func spot(_ r: CGRect) -> CoachSpot { CoachSpot(rect: r, shape: .capsule) }
        return [
            "care": spot(CGRect(x: w - s.right - 86, y: h - max(s.bottom, 8) - 90, width: 70, height: 70)),
            "come": spot(CGRect(x: w - s.right - 190, y: h - max(s.bottom, 8) - 170, width: 177, height: 56)),
            "row-dress": spot(CGRect(x: w - s.right - 190, y: h - max(s.bottom, 8) - 420, width: 177, height: 56)),
            "release": spot(CGRect(x: s.left + 10, y: s.top + 2, width: 140, height: 56)),
            "goout": spot(CGRect(x: s.left + 10, y: h * 0.6, width: 72, height: 66)),
            "bag": spot(CGRect(x: s.left + 10, y: h * 0.5, width: 72, height: 66)),
            "town-tabs": spot(CGRect(x: 16, y: s.top + 60, width: w - 32, height: 50)),
        ]
    }

    /// Measured card heights (window points) as the game reports them on that class of device, per step kind.
    static func naturals(_ d: Dev, _ step: TutorialStep) -> (CGFloat, CGFloat, CGFloat) {
        let scale = padScale(d)
        switch step.kind {
        case .intro:
            let wide = d.size.width > d.size.height * 1.2          // (the sideways intro: the wide three-column card, 165 pt on the SE, 177 pt elsewhere, as measured)
            if wide { let h: CGFloat = d.size.height < 420 ? 165 : 177; return (h * (d.isPad ? scale : 1), h, h) }
            return d.isPad ? (300 * scale, 250 * scale, 300) : ((d.size.height > 800 ? 282 : 360), 248, 324)
        case .card: let h: CGFloat = (step.text == nil ? 120 : 190) * scale; return (h, 150, 150)
        default: let h: CGFloat = (step.text == nil ? 129 : 160) * (d.isPad ? scale : 1); return (h, 150, 129)
        }
    }

    static func inputs(_ d: Dev, _ step: TutorialStep, jelmiko: CGRect?) -> TourInputs {
        let spots = Self.spots(d)
        var spot: CoachSpot? = nil
        if let t = step.target { spot = t == "jelmiko" ? jelmiko.map { CoachSpot(rect: $0, shape: .capsule) } : spots[t] }
        let n = naturals(d, step)
        return TourInputs(step: step, size: d.size, safe: d.safe, isPad: d.isPad, padScale: padScale(d), spot: spot, spots: spots, jelmiko: jelmiko, natural: n.0, naturalSmall: n.1, naturalCentre: n.2)
    }

    /// ~20 Jelmiko rects: a 5 x 4 grid over the screen (his circle is 34 % of the short side), the card's own middle, and none.
    static func jelmikoRects(_ d: Dev, under: CGRect) -> [CGRect?] {
        let dia = min(d.size.width, d.size.height) * 0.34
        var out: [CGRect?] = [nil, CGRect(x: under.midX - dia / 2, y: under.midY - dia / 2, width: dia, height: dia)]
        for gx in 0..<5 { for gy in 0..<4 {
            out.append(CGRect(x: d.size.width * (CGFloat(gx) + 0.5) / 5 - dia / 2, y: d.size.height * (CGFloat(gy) + 0.5) / 4 - dia / 2, width: dia, height: dia))
        } }
        return out
    }

    func testTheCardNeverReactsToTheJelmiko() {
        var checked = 0
        for d in Self.devices {
            for step in Tutorial.homeSteps where step.kind != .arrival {
                let base = TourLayout.plan(Self.inputs(d, step, jelmiko: nil))
                for j in Self.jelmikoRects(d, under: base.frame) {
                    let p = TourLayout.plan(Self.inputs(d, step, jelmiko: j))
                    XCTAssertEqual(p, base, "\(d.name) / \(step.id): the card moved with the Jelmiko at \(String(describing: j))")
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 1000)
    }

    func testFixedLimits() {
        let intro = Tutorial.homeSteps.first { $0.kind == .intro }!
        for d in Self.devices {
            let p = TourLayout.plan(Self.inputs(d, intro, jelmiko: nil))
            let landscape = d.size.width > d.size.height * 1.2
            if !d.isPad && !landscape {
                XCTAssertFalse(p.hidesRow, "\(d.name): the top row must always be drawn upright")
                XCTAssertLessThanOrEqual(p.frame.maxY, d.size.height * 0.5 + 0.5, "\(d.name): the intro card reaches below half the screen (\(p.frame.maxY))")
                XCTAssertEqual(p.scale, 1, "\(d.name): the upright intro is not scaled")
            }
            if d.isPad && !landscape { XCTAssertLessThanOrEqual(p.frame.maxY, d.size.height * 0.45 + 0.5, "\(d.name): the intro card reaches below 45 % of the height") }
            if d.isPad { XCTAssertGreaterThanOrEqual(p.frame.minY, d.safe.top + 84 - 0.5, "\(d.name): the card is on the iPad's top row") }
        }
    }

    /// Owner: "all textboxes designed similarly, no variations, it has to be exact": ONE card width per device and orientation for every step; phones upright also one left edge (16 pt), phones sideways one right edge for the pane cards.
    func testOneCardWidthPerDeviceAndOrientation() {
        for d in Self.devices {
            let landscape = d.size.width > d.size.height * 1.2
            let intro = Tutorial.homeSteps.first { $0.kind == .intro }!
            let first = Tutorial.homeSteps.first { $0.kind != .intro && $0.kind != .arrival }!
            // (the sideways intro is the one allowed wider card: see testWideIntroSideways)
            let w0 = TourLayout.plan(Self.inputs(d, landscape ? first : intro, jelmiko: nil)).frame.width
            var rights = Set<Int>()
            for step in Tutorial.homeSteps where step.kind != .arrival && !(landscape && step.kind == .intro) {
                let p = TourLayout.plan(Self.inputs(d, step, jelmiko: nil))
                XCTAssertEqual(p.frame.width, w0, accuracy: 0.5, "\(d.name) / \(step.id): card width \(p.frame.width) is not the intro's \(w0)")
                if !d.isPad && !landscape {
                    XCTAssertEqual(p.frame.minX, d.safe.left + 16, accuracy: 0.5, "\(d.name) / \(step.id): left edge")
                    XCTAssertEqual(p.frame.width, d.size.width - d.safe.left - d.safe.right - 32, accuracy: 0.5, "\(d.name) / \(step.id): width is not the screen minus 32")
                }
                if !d.isPad && landscape && p.frame.maxX > d.size.width * 0.8 { rights.insert(Int(p.frame.maxX.rounded())) }
            }
            if !d.isPad && landscape { XCTAssertLessThanOrEqual(rights.count, 1, "\(d.name): the pane cards do not share one right edge \(rights)") }
        }
    }

    /// Owner: "make it a longer rectangle width wise and center": the sideways intro card is wide, short and centred (equal margins), at the sideways top-centre cards' top edge; about 62 % of a roomy phone, 60 % of an iPad, as wide as fits on the smallest phone; its bottom no lower than 55 % (roomy) / 62 % (SE) of the height.
    func testWideIntroSideways() {
        let intro = Tutorial.homeSteps.first { $0.kind == .intro }!
        for d in Self.devices where d.size.width > d.size.height * 1.2 {
            let p = TourLayout.plan(Self.inputs(d, intro, jelmiko: nil))
            XCTAssertEqual(p.frame.minX, d.size.width - p.frame.maxX, accuracy: 0.5, "\(d.name): the intro card is not centred")
            XCTAssertFalse(p.hidesRow, "\(d.name): the wide intro never hides the top row")
            if d.isPad { XCTAssertEqual(p.frame.width, d.size.width * 0.6, accuracy: 0.5, "\(d.name)") }
            else if d.size.height >= 420 {
                XCTAssertEqual(p.frame.width, d.size.width * 0.62, accuracy: 0.5, "\(d.name)")
                XCTAssertLessThanOrEqual(p.frame.maxY, d.size.height * 0.55 + 0.5, "\(d.name): the wide intro reaches below 55 % of the height")
            } else {
                XCTAssertGreaterThanOrEqual(p.frame.minX, Coach.railClear - 0.5, "\(d.name): the wide intro is on the rail")
                XCTAssertLessThanOrEqual(p.frame.maxY, d.size.height * 0.62 + 0.5, "\(d.name): the wide intro reaches below 62 % of the height")
            }
            if !d.isPad { XCTAssertEqual(p.frame.minY, d.safe.top + 64.5, accuracy: 0.5, "\(d.name): not at the sideways top-centre cards' top edge") }
        }
    }

    /// The town step ("Where To?") held sideways: no map label is under the card. Phone: the map's right limit is 12 pt before the card's pane and the map stays big (about 390 pt on the SE, 490 on the Pro Max); iPad: the card stands within the map's span (over the sky), never over the tile block beside it.
    func testTownMapAndCardDoNotOverlapSideways() {
        let town = Tutorial.homeSteps.first { $0.id == "out.town" }!
        var checked = 0
        for d in Self.devices where d.size.width > d.size.height * 1.2 {
            let p = TourLayout.plan(Self.inputs(d, town, jelmiko: nil))
            if d.isPad {
                let m = TourLayout.townPadMap(size: d.size, padScale: Self.padScale(d))
                XCTAssertGreaterThanOrEqual(p.frame.minX, m.minX - 0.5, "\(d.name): the town card starts left of the map")
                XCTAssertLessThanOrEqual(p.frame.maxX, m.maxX + 0.5, "\(d.name): the town card reaches the tile block beside the map")
                // the map (sky) starts one row gap under the tab row: the card stands at least 8 pt inside it
                let tabs = Self.spots(d)["town-tabs"]!.rect
                let skyTop = tabs.maxY + Space.row * Self.padScale(d)
                XCTAssertGreaterThanOrEqual(p.frame.minY, skyTop + 8 - 0.5, "\(d.name): the town card straddles the map's top edge")
            } else {
                let right = TourLayout.townMapRight(size: d.size, safe: d.safe)
                XCTAssertLessThanOrEqual(right, p.frame.minX - SidewaysTour.gap + 0.5, "\(d.name): the map reaches the card")
                XCTAssertGreaterThanOrEqual(right - (d.safe.left + 16), 360, "\(d.name): the map is too small")
                // the tile block (starts about y 319 on the SE, 372 on the Pro Max, measured) is pushed 12 pt clear of the card's bottom edge
                let tilesTop: CGFloat = d.size.height < 400 ? 319 : 372
                let clear = TourLayout.townTileClear(cardBottom: p.frame.maxY, tilesTop: tilesTop)
                XCTAssertGreaterThanOrEqual(tilesTop + clear + 12, p.frame.maxY + 12 - 0.5, "\(d.name): the card overlaps the tiles")
                if d.size.height >= 400 { XCTAssertEqual(clear, 0, "\(d.name): an empty band under the map") }
            }
            checked += 1
        }
        XCTAssertEqual(checked, 4)
    }
}
