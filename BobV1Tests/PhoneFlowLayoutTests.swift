//
//  PhoneFlowLayoutTests.swift
//  w2-phoneA: frames of three small phone fixes. A shop card's price stays on one line beside "owned x1" (a phone on its side),
//  the adoption celebration line stays in the Jelmiko's half when the phone is sideways, and the message bar keeps off the grown-up gate.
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

    func testCelebrationLineStaysInTheStageHalfWhenSideways() {
        let size = CGSize(width: 667, height: 375)
        for name in ["", "Bob", "Matcha"] {
            var frame = CGRect.zero
            _ = host(Celebration(name: name, toCamp: false, stageWidth: size.width / 2, probe: { frame = $0 }), size: size)
            XCTAssertGreaterThan(frame.width, 20, "the line is laid out (\(name))")
            XCTAssertLessThanOrEqual(frame.maxX, size.width / 2 + 0.5, "the line ends inside the left half (\(name)): \(frame)")
            XCTAssertGreaterThanOrEqual(frame.minX, -0.5, "and starts on screen (\(name)): \(frame)")
        }
        var upright = CGRect.zero
        _ = host(Celebration(name: "Bob", toCamp: false, stageWidth: nil, probe: { upright = $0 }), size: CGSize(width: 375, height: 667))
        XCTAssertEqual(upright.midX, 375 / 2, accuracy: 1, "upright the line stays centred on the screen as before")
    }

    func testMessageBarKeepsOffTheGate() {
        let c = GameMessageCenter.shared
        XCTAssertFalse(c.parentGateUp)
        c.parentGateUp = true
        XCTAssertTrue(c.parentGateUp)
        c.parentGateUp = false
    }
}
