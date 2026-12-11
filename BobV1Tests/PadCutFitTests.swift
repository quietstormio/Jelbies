//
//  PadCutFitTests.swift
//  w2-padcut: the Dress up picture on iPad. A tall narrow pane (the iPad's leading pane) is limited by its WIDTH: the Jelmiko plus the two slot columns fit across it, and his feet / hat room stay
//  inside the height. A phone, or an area wide enough for the height rule, keeps the old framing exactly.
//

import XCTest
import SwiftUI
@testable import BobV1

final class PadCutFitTests: XCTestCase {
    func testNarrowTallPaneFitsTheWidth() {
        for (w, h) in [(CGFloat(354), CGFloat(1000)), (445, 1050), (330, 900), (500, 1000)] {
            let f = DressUpFigure.figureFit(width: w, height: h, pad: true)
            let s = f.fill * h                                  // the square picture's side
            XCTAssertLessThanOrEqual(s * DressUpFigure.bodyShare + DressUpFigure.columnsWidth, w + 0.5, "Jelmiko + slot columns wider than the pane \(w)x\(h)")
            XCTAssertLessThanOrEqual(f.fill, DressUpFigure.fill)
            let top = f.floorAt * h - s * HeadPortraitKey.actionFloorFraction, bottom = top + s
            XCTAssertGreaterThanOrEqual(top, -0.5, "picture (hat room) above the pane \(w)x\(h)")
            XCTAssertLessThanOrEqual(bottom, h + 0.5, "picture below the pane \(w)x\(h)")
        }
    }
    func testWideAreaAndPhoneKeepTheHeightRule() {
        let wide = DressUpFigure.figureFit(width: 900, height: 600, pad: true)
        XCTAssertEqual(wide.fill, DressUpFigure.fill); XCTAssertEqual(wide.floorAt, DressUpFigure.floorAt)
        for (w, h) in [(CGFloat(361), CGFloat(385)), (370, 385), (354, 300)] {          // phone portrait areas (the rule is off there)
            let p = DressUpFigure.figureFit(width: w, height: h, pad: false)
            XCTAssertEqual(p.fill, DressUpFigure.fill); XCTAssertEqual(p.floorAt, DressUpFigure.floorAt)
        }
    }
}
