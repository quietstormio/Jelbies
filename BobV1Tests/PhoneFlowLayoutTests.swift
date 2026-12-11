//
//  PhoneFlowLayoutTests.swift
//  w2-phoneA: a shop card's price stays on one line beside "owned x1" (a phone on its side).
//

import XCTest
import SwiftUI
@testable import BobV1

@MainActor
final class PhoneFlowLayoutTests: XCTestCase {
    /// Hosts `view` in a window of `size`, lets it lay out, and returns after a short run-loop spin.
    private func host<V: View>(_ view: V, size: CGSize) -> UIWindow {
        let w = UIWindow(frame: CGRect(origin: .zero, size: size))
        let vc = UIHostingController(rootView: view.frame(width: size.width, height: size.height, alignment: .topLeading))
        w.rootViewController = vc; w.makeKeyAndVisible()
        vc.view.frame = w.bounds; vc.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        return w
    }

    private func priceSize(width: CGFloat, note: String?, price: Int = 20) -> CGSize {
        var got = CGSize.zero
        let row = ShopPriceRow(price: price, afford: true, ownedNote: note, sc: 1, probe: { got = $0 })
        _ = host(row, size: CGSize(width: width, height: 80))
        return got
    }

    func testPriceStaysOnOneLineBesideOwnedNote() {
        let wide = priceSize(width: 400, note: "owned x1")
        XCTAssertGreaterThan(wide.width, 10)
        for w in [150, 130, 112, 100] as [CGFloat] {
            for note in ["owned x1", "owned x12", "Owned"] {
                let s = priceSize(width: w, note: note)
                XCTAssertEqual(s.height, wide.height, accuracy: 0.5, "a price of 20 is one line in a \(w) pt card beside \"\(note)\"")
                XCTAssertEqual(s.width, wide.width, accuracy: 0.5, "and keeps its own width")
            }
        }
        let big = priceSize(width: 110, note: "owned x4", price: 1500)
        XCTAssertEqual(big.height, priceSize(width: 400, note: nil, price: 1500).height, accuracy: 0.5, "four digits too")
    }

    func testCelebrationCaptionIsOneLineUnderTheStageWhenSideways() throws {
        try XCTSkipIf(HUDLayout.isPad, "the phone's sideways path; the iPad's own is pinned by PadFirstRunTests.testCelebrationSidewaysStaysInTheStagePane")
        for (size, inset) in [(CGSize(width: 667, height: 375), CGFloat(0)), (CGSize(width: 932, height: 430), CGFloat(21)), (CGSize(width: 956, height: 440), CGFloat(21))] {
            for text in [("Bob", false), ("Lavender", true), ("Sugar Cloud 2", true)] {
                var frame = CGRect.zero
                let y = Celebration.captionCentreY(size: size, bottomInset: inset)
                _ = host(Celebration(name: text.0, toCamp: text.1, stageWidth: size.width / 2, captionY: y, probe: { frame = $0 }).ignoresSafeArea(), size: size)          // (the room's page is full-bleed like this)
                XCTAssertGreaterThan(frame.width, 20, "laid out (\(text.0))")
                XCTAssertLessThanOrEqual(frame.maxX, size.width / 2 + 0.5, "inside the left half (\(text.0), \(size)): \(frame)")
                XCTAssertGreaterThanOrEqual(frame.minX, 0, "on screen (\(text.0)): \(frame)")
                XCTAssertLessThanOrEqual(frame.height, 34, "one line (\(text.0), \(size)): \(frame)")
                XCTAssertLessThanOrEqual(frame.maxY, size.height - inset - 8, "at least 8 pt above the bottom safe edge (\(text.0), \(size)): \(frame)")
                let us = min(size.width / 2 / 440, (size.height - 8) / 470), pedestalBottom = (size.height - 470 * us) / 2 + 430 * us - Celebration.stageLift(size: size, bottomInset: inset)
                XCTAssertLessThanOrEqual(pedestalBottom + 8, frame.minY + 0.5, "8 pt clear under the pedestal (\(text.0), \(size)): \(frame)")
                XCTAssertEqual(frame.midX, size.width / 4, accuracy: 4, "centred on the Jelmiko's column (\(text.0))")
                XCTAssertEqual(frame.midY, y, accuracy: 4, "at the caption line")
            }
        }
        var upright = CGRect.zero
        _ = host(Celebration(name: "Bob", toCamp: false, probe: { upright = $0 }), size: CGSize(width: 375, height: 667))
        XCTAssertEqual(upright.midX, 375 / 2, accuracy: 1, "upright the line stays centred on the screen as before")
    }

    /// The shoe try-on frame holds the tallest species (Matcha's antenna balls at their largest) with a margin, and the soles with room for both shoes.
    func testShoeFrameHoldsTheTallestHeadPieceAndTheShoes() {
        let top = MelonController.shoeFrameFocus + MelonController.shoeFrameSpan / 2, bottom = MelonController.shoeFrameFocus - MelonController.shoeFrameSpan / 2
        XCTAssertGreaterThanOrEqual(top, MelonController.tallestHeadTop + 0.02, "the antenna balls end inside the frame with a margin")
        XCTAssertLessThanOrEqual(bottom, -0.5, "the soles and both shoes are inside the frame")
        XCTAssertGreaterThan(MelonController.shoeFrameSpan, 2.2, "not tighter than the old frame that cut Matcha's antennae")
    }
}
