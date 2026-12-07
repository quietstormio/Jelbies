//
//  CrashGuardTests.swift
//  Five cheap crash guards (job J11): odd but possible states that used to trap or crash must now be harmless, and normal values must stay exactly as they were.
//

import XCTest
import Metal
import simd
import SwiftUI
import UIKit
@testable import BobV1

@MainActor
final class CrashGuardTests: XCTestCase {
    static let pngDir = "/private/tmp/claude-501/s/594330313949/scratchpad/sweep3/j11/png"

    // MARK: 1. the shared camera aspect never becomes inf / NaN / 0

    private func withSavedAspect(_ body: () -> Void) {
        let old = GameCamera.aspect
        defer { _ = GameCamera.camera(aspect: old); GameCamera.aspect = old }
        body()
    }
    private func assertAspectUsable(_ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(GameCamera.aspect.isFinite && GameCamera.aspect > 0, "\(what): GameCamera.aspect is \(GameCamera.aspect)", file: file, line: line)
    }

    func testTossAimHandZeroHeightKeepsAspectUsable() {
        withSavedAspect {
            _ = TossAim.hand(at: .zero, size: CGSize(width: 400, height: 0))
            assertAspectUsable("hand 400x0")
        }
    }
    func testTossAimHandZeroSizeKeepsAspectUsable() {
        withSavedAspect {
            _ = TossAim.hand(at: .zero, size: .zero)
            assertAspectUsable("hand 0x0")
        }
    }
    func testTossAimHandTinySizeIsNil() {
        withSavedAspect {
            XCTAssertNil(TossAim.hand(at: .zero, size: CGSize(width: 400, height: 0)))
            XCTAssertNil(TossAim.hand(at: .zero, size: CGSize(width: 0, height: 800)))
            XCTAssertNil(TossAim.hand(at: .zero, size: CGSize(width: 1, height: 800)))
            XCTAssertNil(TossAim.hand(at: .zero, size: CGSize(width: 400, height: 1)))
            assertAspectUsable("hand tiny")
        }
    }
    func testThoughtBubbleProjectZeroWidthKeepsAspectUsable() {
        withSavedAspect {
            _ = ThoughtBubbleView.project(SIMD3(0, 1, 0), size: CGSize(width: 0, height: 800), focus: 0)
            assertAspectUsable("project 0x800")
        }
    }
    func testDirectNaNWriteIsRejected() {
        withSavedAspect {
            let good: Float = 0.75
            GameCamera.aspect = good
            GameCamera.aspect = .nan
            XCTAssertEqual(GameCamera.aspect, good, "NaN write must keep the old value")
        }
    }
    func testDirectInfZeroNegativeWritesAreRejected() {
        withSavedAspect {
            let good: Float = 0.75
            GameCamera.aspect = good
            for bad in [Float.infinity, -Float.infinity, 0, -1, -Float.leastNonzeroMagnitude] {
                GameCamera.aspect = bad
                XCTAssertEqual(GameCamera.aspect, good, "write of \(bad) must keep the old value")
            }
        }
    }
    func testCameraWithBadAspectKeepsStoredAspectUsable() {
        withSavedAspect {
            for bad in [Float.nan, Float.infinity, 0] {
                _ = GameCamera.camera(aspect: bad)
                assertAspectUsable("camera(aspect: \(bad))")
            }
        }
    }
    func testNormalSizesSetAspectExactly() {
        withSavedAspect {
            for s in [CGSize(width: 393, height: 852), CGSize(width: 440, height: 956), CGSize(width: 375, height: 667), CGSize(width: 1024, height: 1366), CGSize(width: 1366, height: 1024), CGSize(width: 603, height: 1311)] {
                let expect = Float(s.width / s.height)
                _ = GameCamera.camera(aspect: expect)
                XCTAssertEqual(GameCamera.aspect.bitPattern, expect.bitPattern, "camera(aspect:) \(s)")
                GameCamera.aspect = 0.5
                _ = ThoughtBubbleView.project(SIMD3(0, 1, 0), size: s, focus: 0)
                XCTAssertEqual(GameCamera.aspect.bitPattern, expect.bitPattern, "project \(s)")
                GameCamera.aspect = 0.5
                _ = TossAim.hand(at: CGPoint(x: s.width / 2, y: s.height / 2), size: s)
                XCTAssertEqual(GameCamera.aspect.bitPattern, expect.bitPattern, "hand \(s)")
            }
        }
    }

    // MARK: 2. the title backdrop with a zero / tiny size

    private func renderBackdrop(_ s: CGSize) -> Data? {
        let r = ImageRenderer(content: TitleBackdrop(still: true, size: s, landscape: s.width > s.height).frame(width: s.width, height: s.height))
        r.scale = 1
        return r.uiImage?.pngData()
    }
    /// Writes the five real-size pictures twice (run1 / run2) so a before / after comparison can first prove the render is repeatable.
    func testBackdropPicturesAtRealSizes() throws {
        let dir = Self.pngDir + "/" + (ProcessInfo.processInfo.environment["BACKDROP_TAG"] ?? "current")
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for run in 1...2 {
            for s in [CGSize(width: 393, height: 852), CGSize(width: 440, height: 956), CGSize(width: 375, height: 667), CGSize(width: 1024, height: 1366), CGSize(width: 1366, height: 1024)] {
                let d = try XCTUnwrap(renderBackdrop(s), "no picture for \(s)")
                try d.write(to: URL(fileURLWithPath: "\(dir)/run\(run)_\(Int(s.width))x\(Int(s.height)).png"))
            }
        }
    }
    func testBackdropZeroSizeDoesNotTrap() {
        for s in [CGSize.zero, CGSize(width: 1366, height: 0), CGSize(width: 0, height: 800), CGSize(width: 1, height: 1)] {
            _ = renderBackdrop(s)
        }
    }

    // MARK: 3. a renderer freed while it still owns a frame

    /// Builds a renderer the way the GPU tests do, takes a frame permit with `beginFrame()`, never draws, and lets it go.
    func testRendererFreedWhileOwningAFrame() throws {
        weak var weakRen: MelonRenderer?
        try autoreleasepool {
            let s = try XCTUnwrap(GpuOptPerfTests.Scene(n: 1, W: 128, H: 128))
            weakRen = s.ren
            s.ren.beginFrame()
        }
        XCTAssertNil(weakRen, "the renderer should be freed here (if not, something retains it and this test proves nothing)")
    }
    /// Control: a normal frame (begin, draw, commit, finish) then free: fine before and after.
    func testRendererFreedAfterANormalFrame() throws {
        weak var weakRen: MelonRenderer?
        try autoreleasepool {
            let s = try XCTUnwrap(GpuOptPerfTests.Scene(n: 1, W: 128, H: 128))
            weakRen = s.ren
            s.frame(wait: true)
            s.frame(wait: true)
        }
        XCTAssertNil(weakRen)
    }

    // MARK: 4. the tail debug read-outs are not written unless a test asks

    func testTailDebugReadoutsStayUntouchedByDefault() {
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        Skinner.dbgTailLiftMax = -9; Skinner.dbgTailWeightMin = 1; Skinner.dbgTailLift = 0
        let sc = HoldWearTests.Scene(species: 1)
        for _ in 0..<30 { sc.step(touched: false); _ = sc.skin() }
        XCTAssertEqual(Skinner.dbgTailLiftMax, -9, "a tailed body was skinned and the debug read-out was written without the switch")
        XCTAssertEqual(Skinner.dbgTailWeightMin, 1)
        XCTAssertEqual(Skinner.dbgTailLift, 0)
    }

}
