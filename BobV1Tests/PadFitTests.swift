//
//  PadFitTests.swift
//  The shared iPad card scale (UI/PadFit.swift): 1 on iPhone always; on iPad about 1.25 at 744 pt (mini) rising to 1.5 at 1032 pt (13-inch), falling toward 1 in a small window.
//

import XCTest
import SwiftUI
@testable import BobV1

@MainActor
final class PadFitTests: XCTestCase {
    func testScaleIsOneOnPhoneAndSteppedOnPad() {
        for short in [320, 375, 430, 744, 1032, 1376] as [CGFloat] {
            let s = HUDLayout.padCardScale(short: short)
            if HUDLayout.isPad {
                XCTAssertGreaterThanOrEqual(s, 1, "\(short)")
                XCTAssertLessThanOrEqual(s, 1.5, "\(short)")
            } else {
                XCTAssertEqual(s, 1, "an iPhone is never scaled (\(short))")
            }
        }
        if HUDLayout.isPad {
            XCTAssertEqual(HUDLayout.padCardScale(short: 744), 1.25, accuracy: 0.001)
            XCTAssertEqual(HUDLayout.padCardScale(short: 1032), 1.5, accuracy: 0.001)
            XCTAssertEqual(HUDLayout.padCardScale(short: 1376), 1.5, accuracy: 0.001, "capped at 1.5")
            XCTAssertLessThan(HUDLayout.padCardScale(short: 600), 1.25, "a small split-view window gets less")
            XCTAssertEqual(HUDLayout.padCardScale(short: 300), 1, accuracy: 0.001, "never below 1")
            XCTAssertEqual(HUDLayout.padCardScale(size: CGSize(width: 1376, height: 1032)), HUDLayout.padCardScale(short: 1032), "the SHORT side decides")
        }
    }

    /// The layout reports child size x scale (bounds = drawn size) and lays the child out in design points.
    func testLayoutOwnsTheScaledSize() {
        let host = UIHostingController(rootView: PadScaled(scale: 1.5) { Color.red.frame(width: 200, height: 100) })
        let size = host.sizeThatFits(in: CGSize(width: 1000, height: 1000))
        XCTAssertEqual(size.width, 300, accuracy: 0.5)
        XCTAssertEqual(size.height, 150, accuracy: 0.5)
        let plain = UIHostingController(rootView: PadScaled(scale: 1) { Color.red.frame(width: 200, height: 100) })
        XCTAssertEqual(plain.sizeThatFits(in: CGSize(width: 1000, height: 1000)).width, 200, accuracy: 0.5)
    }
}
