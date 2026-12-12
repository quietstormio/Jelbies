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

    // MARK: - the continuous page scale (PadFillLayout.largestScale)

    func testLargestScaleIsContinuousAndRoundedDown() {
        XCTAssertEqual(PadFillLayout.largestScale(maxScale: 1.8, minScale: 1, fits: { $0 <= 1.3634 }), 1.363, accuracy: 0.0005)
        XCTAssertEqual(PadFillLayout.largestScale(maxScale: 1.8, minScale: 1, fits: { $0 <= 1.8 }), 1.8, accuracy: 0.0005, "everything fits: the top")
        XCTAssertEqual(PadFillLayout.largestScale(maxScale: 1.8, minScale: 1, fits: { $0 <= 1.5 }), 1.5, accuracy: 0.0015, "exactly on a step: never above it")
        XCTAssertLessThanOrEqual(PadFillLayout.largestScale(maxScale: 1.8, minScale: 1, fits: { $0 <= 1.5 }), 1.5)
    }

    func testLargestScaleSkipsAGapAndHonoursTheFloor() {
        // fit is not monotone: true on [1.0, 1.2] and [1.5, 1.52] (the scan finds the upper island first)
        let island: (CGFloat) -> Bool = { ($0 >= 1.0 && $0 <= 1.2) || ($0 >= 1.5 && $0 <= 1.52) }
        XCTAssertEqual(PadFillLayout.largestScale(maxScale: 1.8, minScale: 1, fits: island), 1.52, accuracy: 0.002)
        XCTAssertEqual(PadFillLayout.largestScale(maxScale: 1.8, minScale: 1, fits: { _ in false }), 1, "nothing fits: minScale")
        XCTAssertEqual(PadFillLayout.largestScale(maxScale: 1.8, minScale: 1.3, fits: { _ in false }), 1.3, "nothing fits: minScale 1.3")
        var asked: [CGFloat] = []
        let s = PadFillLayout.largestScale(maxScale: 1.8, minScale: 1.3, fits: { asked.append($0); return $0 <= 1.2 })
        XCTAssertEqual(s, 1.3, "a page that fits only below the floor lands on the floor")
        XCTAssertGreaterThanOrEqual(asked.min() ?? 9, 1.3 - 1e-6, "never asked about a scale under 1.3")
    }

    // MARK: - the equal bands (PadTwoColumnLayout.split)

    func testSplitMakesTheTwoBandsEqual() {
        let r = PadTwoColumnLayout.split(H: 900, hdr: 60, btn: 74, why: 24, headerInset: 4, lmin: 300, lmax: 500, rmin: 280, rmax: 520)
        XCTAssertEqual(r.colsH, 500, accuracy: 0.001, "the columns grow to the smaller maximum")
        let above = r.y1 - (60 - 4), below = (900 - 74) - (r.y1 + r.colsH)
        XCTAssertEqual(above, r.V, accuracy: 0.001); XCTAssertEqual(below, r.V, accuracy: 0.001)
        XCTAssertEqual(above, below, accuracy: 0.001, "equal bands above and below the columns")
    }

    func testSplitClampsTheColumnsAndKeepsRoomForTheWhyLine() {
        let tall = PadTwoColumnLayout.split(H: 2000, hdr: 60, btn: 74, why: 24, headerInset: 4, lmin: 300, lmax: 500, rmin: 280, rmax: 520)
        XCTAssertEqual(tall.colsH, 500, accuracy: 0.001, "never above the columns' maximum")
        let tight = PadTwoColumnLayout.split(H: 60 + 74 + 300 + 2 * 28 - 4, hdr: 60, btn: 74, why: 24, headerInset: 4, lmin: 300, lmax: 500, rmin: 280, rmax: 520)
        XCTAssertEqual(tight.colsH, 300, accuracy: 0.001, "never under the larger minimum")
        XCTAssertGreaterThanOrEqual(tight.V, 24 + 4 - 0.001, "at the page's own minimum height the band still holds the why line")
        let mid = PadTwoColumnLayout.split(H: 60 + 74 + 400 + 90, hdr: 60, btn: 74, why: 24, headerInset: 4, lmin: 300, lmax: 500, rmin: 280, rmax: 520)
        XCTAssertGreaterThanOrEqual(mid.V, 28 - 0.001)
        XCTAssertGreaterThanOrEqual(mid.colsH, 300); XCTAssertLessThanOrEqual(mid.colsH, 500)
        let odd = PadTwoColumnLayout.split(H: 900, hdr: 60, btn: 74, why: 24, headerInset: 4, lmin: 200, lmax: 350, rmin: 400, rmax: 380)
        XCTAssertEqual(odd.colsH, 400, accuracy: 0.001, "a maximum under the minimum never wins")
    }

    // MARK: - the card grid absorbs height through its width (CardGridLayout)

    func testGridWidthSolveAndFloor() {
        XCTAssertEqual(CardGridLayout.lowestWidth(476.8, columns: 2, spacing: 10, minCard: 130, maxSlack: 24), 452.8, accuracy: 0.001, "24 of slack")
        XCTAssertEqual(CardGridLayout.lowestWidth(400, columns: 3, spacing: 10, minCard: 130, maxSlack: 24), 400, accuracy: 0.001, "three 130 cards need 410: nothing to give")
        XCTAssertEqual(CardGridLayout.lowestWidth(876, columns: 3, spacing: 10, minCard: 130, maxSlack: 24), 852, accuracy: 0.001)
        let lin: (CGFloat) -> CGFloat = { 100 + $0 * 0.5 }
        XCTAssertEqual(CardGridLayout.solveWidth(lo: 400, w: 480, target: 1000, heightAt: lin), 480, "enough height: the full width")
        let w = CardGridLayout.solveWidth(lo: 400, w: 480, target: 330, heightAt: lin)
        XCTAssertEqual(lin(w), 330, accuracy: 0.05); XCTAssertLessThanOrEqual(lin(w), 330)
        XCTAssertEqual(CardGridLayout.solveWidth(lo: 400, w: 480, target: 10, heightAt: lin), 400, accuracy: 0.05, "never under the floor")
    }

    private final class Frames { var f: [Int: CGRect] = [:] }
    private struct GridProbe: View {
        let box: Frames
        var body: some View {
            CardGridLayout(columns: 2, spacing: 10) {
                ForEach(0..<4, id: \.self) { i in
                    VStack(spacing: 0) { Color.orange.aspectRatio(134 / 94, contentMode: .fit); Color.clear.frame(height: 50) }
                        .background(GeometryReader { g in Color.clear.onAppear { box.f[i] = g.frame(in: .named("grid")) } })
                }
            }
            .coordinateSpace(name: "grid")
        }
    }
    func testGridAbsorbsHeightThroughItsWidthAndStaysLeading() {
        let box = Frames()
        let host = UIHostingController(rootView: GridProbe(box: box).frame(width: 476.8, height: 427, alignment: .topLeading))
        let win = UIWindow(frame: CGRect(x: 0, y: 0, width: 600, height: 600))
        win.rootViewController = host; win.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(box.f.count, 4)
        let gridW = (box.f[1]?.maxX ?? 0) - (box.f[0]?.minX ?? 0)
        XCTAssertEqual(gridW, 476.8, accuracy: 0.5, "the cards keep the full column width (the pictures, not the width, give up the height)")
        XCTAssertEqual(box.f[0]?.minX ?? -1, 0, accuracy: 0.5, "cards are leading-aligned")
        XCTAssertEqual(box.f[2]?.minX ?? -1, 0, accuracy: 0.5)
        let bottom = box.f[2]?.maxY ?? 0
        XCTAssertLessThanOrEqual(bottom, 427 + 0.5, "inside the height offered")
        XCTAssertGreaterThanOrEqual((box.f[0]?.width ?? 0), 130)
        XCTAssertLessThan(bottom, 437, "the full-width cards would be 437 tall: they were given the 427 offered")
    }

    // MARK: - the carousel and the plan log

    func testCarouselCardWidthFollowsHeightWithinItsBounds() {
        XCTAssertEqual(CarouselFillLayout.widest(visible: 446, count: 4, gap: 10), 446 - 50 - 10, accuracy: 0.001, "does not all fit: leave 50 of the next card")
        XCTAssertEqual(CarouselFillLayout.widest(visible: 700, count: 4, gap: 10), 167.5, accuracy: 0.001, "all fit: they share the row")
        XCTAssertEqual(CarouselFillLayout.widest(visible: 190, count: 4, gap: 10), 150, "never under the base")
        // height linear in the width: 150 -> 154.5 tall, 386 -> 260 tall
        XCTAssertEqual(CarouselFillLayout.cardWidth(target: 100, lo: 150, hi: 386, hLo: 154.5, hHi: 260), 150, "never under the base")
        XCTAssertEqual(CarouselFillLayout.cardWidth(target: 999, lo: 150, hi: 386, hLo: 154.5, hHi: 260), 386, "never over the widest")
        let w = CarouselFillLayout.cardWidth(target: 207.25, lo: 150, hi: 386, hLo: 154.5, hHi: 260)
        XCTAssertEqual(w, 268, accuracy: 0.5)
    }

    func testCarouselColumnBiasShowsEnoughOfTheNextCard() {
        XCTAssertEqual(LobbyColumnBias.carousel(343.8), 14.2, accuracy: 0.05, "two cards and a 23.8 pt sliver: 14.2 more")
        XCTAssertEqual(LobbyColumnBias.carousel(446), 0, "126 pt of the third card already show")
        XCTAssertEqual(LobbyColumnBias.carousel(468.5), 0)
        XCTAssertLessThanOrEqual(LobbyColumnBias.carousel(321), 24, "never more than 24")
        for cw in stride(from: 340.0, through: 480.0, by: 3.0) {
            let b = LobbyColumnBias.carousel(CGFloat(cw)), k = ((CGFloat(cw) + b + 10) / 160).rounded(.down)
            XCTAssertTrue(CGFloat(cw) + b - k * 160 >= 38 - 0.01 || abs(b - 24) < 0.001, "cw \(cw): sliver \(CGFloat(cw) + b - k * 160) with bias \(b)")
        }
    }

    func testPlanLogIsOffWithoutTheDevSwitch() {
        let name = "PadFitTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; defer { d.removePersistentDomain(forName: name) }
        d.set("1", forKey: "PadPlanLog")
        XCTAssertNil(PadPlanLog.target(devArgs: false, defaults: d))
        XCTAssertEqual(PadPlanLog.target(devArgs: true, defaults: d), "1")
        d.set("0", forKey: "PadPlanLog")
        XCTAssertNil(PadPlanLog.target(devArgs: true, defaults: d))
    }
}
