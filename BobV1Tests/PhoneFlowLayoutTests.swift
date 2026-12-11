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
}
