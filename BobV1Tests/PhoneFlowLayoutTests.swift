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

    /// The adoption line (home / Camp, a short name and the longest the field takes) on every window the game draws: 8 pt clear under the pedestal's lowest drawn edge, 8 pt above the name card (upright) or 16 pt above the bottom safe edge
    /// (sideways), 16 pt from the window's sides and the neighbouring column, centred on the pedestal, type 20 pt or more, one line where it fits at 0.75 of full size, the lift small enough to leave the Jelmiko clear of the title.
    func testCelebrationLineStaysClearOfThePedestalEverywhere() throws {
        let phones: [(CGSize, CGFloat)] = [(CGSize(width: 375, height: 667), 0), (CGSize(width: 667, height: 375), 0), (CGSize(width: 440, height: 956), 0), (CGSize(width: 956, height: 440), 21),
                                           (CGSize(width: 402, height: 874), 0), (CGSize(width: 874, height: 402), 21), (CGSize(width: 320, height: 568), 0)]
        let pads: [(CGSize, CGFloat)] = [(CGSize(width: 744, height: 1133), 0), (CGSize(width: 1133, height: 744), 20), (CGSize(width: 1032, height: 1376), 0), (CGSize(width: 1376, height: 1032), 20)]
        let cases = HUDLayout.isPad ? pads : phones
        let names = [("Bob", false), ("Lavender", true), ("Wwwwwwwwwwwww", false), ("Wwwwwwwwwwwww", true)]
        for (size, inset) in cases {
            let landscape = size.width > size.height
            guard let spot = AdoptionCenter.celebrationSpot(size, landscape: landscape, landH: 150, naming: true, bottomInset: inset) else { XCTFail("no spot \(size)"); continue }
            let scale = HUDLayout.padCardScale(size: size)
            for (name, camp) in names {
                let text = SpringStates.celebrationText(name: name, toCamp: camp)
                let f = AdoptionCenter.celebrationFit(spot, text: text, scale: scale)
                var frame = CGRect.zero
                _ = host(Celebration(name: name, toCamp: camp, stageWidth: spot.stageWidth, captionY: f.centreY, captionX: spot.cx, captionW: spot.width, fontScale: scale, probe: { frame = $0 }).ignoresSafeArea(), size: size)
                let tag = "\(name) \(camp ? "camp" : "home") \(size): \(frame) \(f)"
                XCTAssertGreaterThan(frame.width, 20, "laid out \(tag)")
                XCTAssertGreaterThanOrEqual(f.fit.size, 20 * scale - 0.01, "type 20 pt or more \(tag)")
                XCTAssertLessThanOrEqual(frame.width, spot.width + 0.5, "inside its width \(tag)")
                XCTAssertGreaterThanOrEqual(frame.minX, spot.cx - spot.width / 2 - 0.5, "16 pt from the left \(tag)")
                XCTAssertLessThanOrEqual(frame.maxX, spot.cx + spot.width / 2 + 0.5, "16 pt from the right / the next column \(tag)")
                XCTAssertEqual(frame.midX, spot.cx, accuracy: 2, "centred on the pedestal \(tag)")
                XCTAssertGreaterThanOrEqual(frame.minY, spot.pedestalBottom - f.lift + 8 - 0.5, "8 pt under the pedestal \(tag)")
                XCTAssertLessThanOrEqual(frame.maxY, spot.obstacleEdge - spot.gapBelow + 0.5, "clear of what is under it \(tag)")
                XCTAssertLessThanOrEqual(frame.height, f.fit.height, "the height the fit counted \(tag)")
                XCTAssertLessThanOrEqual(f.lift, size.height * 0.2, "the stage lifts only a little \(tag)")
                if name == "Bob" && !camp { XCTAssertEqual(f.fit.lines, 1, "the short home line is one line \(tag)") }
            }
        }
    }

    /// The shoe try-on frame holds the tallest species (Matcha's antenna balls at their largest) with a margin, and the soles with room for both shoes.
    func testShoeFrameHoldsTheTallestHeadPieceAndTheShoes() {
        let top = MelonController.shoeFrameFocus + MelonController.shoeFrameSpan / 2, bottom = MelonController.shoeFrameFocus - MelonController.shoeFrameSpan / 2
        XCTAssertGreaterThanOrEqual(top, MelonController.tallestHeadTop + 0.02, "the antenna balls end inside the frame with a margin")
        XCTAssertLessThanOrEqual(bottom, -0.5, "the soles and both shoes are inside the frame")
        XCTAssertGreaterThan(MelonController.shoeFrameSpan, 2.2, "not tighter than the old frame that cut Matcha's antennae")
    }
}
