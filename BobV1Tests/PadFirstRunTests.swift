//
//  PadFirstRunTests.swift
//  ipadC: the first-run captions and the cover logo are iPad-sized (card scale) and unchanged on a phone. Run on an iPad simulator (iPad branches) and a phone (phone branches).
//

import XCTest
import SwiftUI
@testable import BobV1

@MainActor
final class PadFirstRunTests: XCTestCase {
    private let sizes = [CGSize(width: 393, height: 852), CGSize(width: 430, height: 932), CGSize(width: 744, height: 1133), CGSize(width: 1032, height: 1376), CGSize(width: 1133, height: 744), CGSize(width: 1376, height: 1032)]
    private func k(_ s: CGSize) -> CGFloat { HUDLayout.isPad ? HUDLayout.padCardScale(size: s) : 1 }

    func testCoverLogoWidth() {
        for s in sizes {
            let u = min(s.width, s.height) / 440
            let phone = min(s.width * 0.8, 360 * max(u, 0.8))
            let want = HUDLayout.isPad ? min(phone, 560 * k(s)) : phone
            XCTAssertEqual(LaunchCurtainArt.logoWidth(s), want, accuracy: 0.01, "\(s)")
            if !HUDLayout.isPad { XCTAssertEqual(LaunchCurtainArt.logoWidth(s), phone, accuracy: 0.001, "phone unchanged \(s)") }
        }
        if HUDLayout.isPad { XCTAssertGreaterThan(LaunchCurtainArt.logoWidth(CGSize(width: 1032, height: 1376)), 560 * 1.4, "13-inch: the 560 cap is raised by the card scale") }
    }

    func testFirstDayCaptionSize() {
        for s in sizes {
            let portrait = s.height >= s.width
            for big in [true, false] {
                let phone: CGFloat = big ? (portrait ? min(40, s.width * 0.1) : 34) : (portrait ? min(25, s.width * 0.065) : 22)
                XCTAssertEqual(FirstDayHomeView.captionSize(big: big, portrait: portrait, size: s), phone * k(s), accuracy: 0.01, "\(s) big \(big)")
            }
        }
    }

    func testOpeningCaptionSize() {
        for s in sizes {
            let portrait = s.height >= s.width
            for long in [true, false] {
                let phone: CGFloat = (portrait ? min(34, s.width * 0.087) : min(32, s.height * 0.085)) * (long ? 0.86 : 1)
                let got = OpeningStoryView.captionSize(size: s, portrait: portrait, long: long)
                if !HUDLayout.isPad { XCTAssertEqual(got, phone, accuracy: 0.001, "phone unchanged \(s)") }
                else {
                    if k(s) > 1.1 { XCTAssertGreaterThan(got, phone * 1.1, "bigger on iPad \(s)") }
                    XCTAssertLessThanOrEqual(got, 34 * k(s) * (long ? 0.86 : 1) + 0.01)
                }
            }
        }
    }

    private func host<V: View>(_ view: V, size: CGSize) {
        let w = UIWindow(frame: CGRect(origin: .zero, size: size))
        let vc = UIHostingController(rootView: view.frame(width: size.width, height: size.height, alignment: .topLeading))
        w.rootViewController = vc; w.makeKeyAndVisible()
        vc.view.frame = w.bounds; vc.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.6))
    }

    /// The upright celebration line is the phone's line times the card scale (1 on a phone), centred in the window.
    func testCelebrationLineIsCardScaled() {
        let size = UIScreen.main.bounds.size
        let up = CGSize(width: min(size.width, size.height), height: max(size.width, size.height))
        var line = CGRect.zero, ref = CGRect.zero
        host(Celebration(name: "Bob", toCamp: false, probe: { line = $0 }), size: up)
        host(Text(SpringStates.celebrationText(name: "Bob", toCamp: false)).font(SK.font(28, .black)).fixedSize().onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { ref = $0 }, size: up)
        let s = HUDLayout.padCardScale(size: HUDLayout.padWindowSize)
        XCTAssertGreaterThan(line.width, 20)
        XCTAssertEqual(line.height, ref.height * s, accuracy: 3 + ref.height * 0.06, "line height = phone height x \(s)")
        XCTAssertEqual(line.midX, up.width / 2, accuracy: 2, "centred")
        if !HUDLayout.isPad { XCTAssertEqual(s, 1) }
    }

    /// iPad sideways: one line in the stage pane, under the pedestal, never reaching the card column, at the card scale. Names from short to the longest the field takes.
    func testCelebrationSidewaysStaysInTheStagePane() throws {
        try XCTSkipUnless(HUDLayout.isPad, "iPad only (the phone's sideways line is pinned by PhoneFlowLayoutTests)")
        let s = UIScreen.main.bounds.size
        let win = CGSize(width: max(s.width, s.height), height: min(s.width, s.height))
        let landH: CGFloat = 150
        let L = AdoptionCenter.padLand(win, landH: landH, pick: false, naming: true)
        let spot = AdoptionCenter.padCelebrationSpot(win, landH: landH, pick: false, naming: true)
        for (name, camp) in [("Bob", false), ("Lavender", true), ("Sugar Cloud 2 Plus", true)] {
            var line = CGRect.zero
            host(Celebration(name: name, toCamp: camp, stageWidth: 2 * spot.x, captionY: spot.y, captionX: spot.x, captionW: spot.width, probe: { line = $0 }).ignoresSafeArea(), size: win)
            XCTAssertGreaterThan(line.width, 20, "laid out \(name)")
            XCTAssertLessThanOrEqual(line.maxX, L.colX - 8, "clear of the card column \(name): \(line)")
            XCTAssertGreaterThanOrEqual(line.minX, L.m, "inside the left margin \(name): \(line)")
            XCTAssertEqual(line.midX, spot.x, accuracy: 3, "centred on the pedestal column \(name)")
            XCTAssertEqual(line.midY, spot.y, accuracy: 4, "at the caption line \(name)")
            XCTAssertLessThanOrEqual(line.height, 40 * HUDLayout.padCardScale(size: win), "one line \(name): \(line)")
            XCTAssertLessThanOrEqual(line.maxY, win.height - 8, "above the bottom edge \(name)")
        }
    }

    func testIntroLogoMomentUsesTheCurtainWidth() throws {
        try XCTSkipUnless(HUDLayout.isPad)
        let s = CGSize(width: 1032, height: 1376)
        XCTAssertEqual(LaunchCurtainArt.logoWidth(s), min(s.width * 0.8, 360 * max(s.width / 440, 0.8), 560 * HUDLayout.padCardScale(size: s)), accuracy: 0.01)
    }
}
