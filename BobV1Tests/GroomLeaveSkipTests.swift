//
//  GroomLeaveSkipTests.swift
//  bath-skip-r1: "Skip" while the Jelbies cheer at the Jelly Spa door goes straight to the fade home and leaves the SAME end state as letting it run.
//
import XCTest
import simd
@testable import BobV1

@MainActor
final class GroomLeaveSkipTests: XCTestCase {
    override func setUp() { RoomLayout.dynamicBoxes = [] }
    override func tearDown() { RoomLayout.dynamicBoxes = []; GameCamera.clearRoam(); GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }

    struct End: Equatable {
        var coins: Int, dirt: [Float], sparkle: [Float], autonomy: [Bool], idleBlocked: [Bool], active: Bool, bookEmpty: Bool, charged: Int, inScene: Bool
        var spots: [SIMD2<Float>]
    }

    /// Runs one whole visit (3 Jelbies, Bubble Spa); `skipAt`: press Skip when the cheer clock reaches it (nil = let it run). Returns the end state and the sim seconds it took.
    private func visit(skipAt: Float?, presses: Int = 1) throws -> (End, Float) {
        let aspect: Float = 603.0 / 1311.0
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: aspect); GameCamera.refreshRoam(aspect: aspect)
        let r = FocusAnyRun(count: 3, peers: true)
        W2CaptureTests.keep.append(r.care); W2CaptureTests.keep.append(r)
        let care = r.care
        care.bath.wallet.add(500, silent: true)
        for (i, a) in r.actors.enumerated() { a.brain?.autonomy = true; a.brain?.restTimer = 1e6; r.place(i, at: JellyRoster.spawnSpots(count: 3)[i]) }
        for _ in 0..<60 { r.tick() }
        let dt = r.actors[0].sim.stepDt
        care.groomBook.fixedDt = dt
        care.groom.openPicker(all: [0, 1, 2]); care.groom.begin(.spa)
        var t: Float = 0, n = 0, pressed = 0
        var endState: End?
        while n < 60 * 60 {
            r.tick(); care.tickGroom(r.actors, dt: dt); t += dt; n += 1
            if let s = skipAt, care.groom.phase == .reveal, care.groom.cheerT >= s, pressed < presses { care.groom.skipLeave(); pressed += 1 }
            if skipAt != nil, pressed > 0, care.groom.phase == .leaveOut || care.groom.phase == .leaveIn, pressed < presses { care.groom.skipLeave(); pressed += 1 }          // (a second tap in the fade does nothing)
            if n > 60, !care.groom.active { break }
        }
        XCTAssertFalse(care.groom.active, "the visit ended")
        let ids = [0, 1, 2]
        endState = End(coins: care.bath.wallet.count,
                       dirt: ids.map { care.jelly($0)?.grime.dirt ?? -1 }, sparkle: ids.map { care.jelly($0)?.grime.sparkle ?? -1 },
                       autonomy: r.actors.map { $0.brain?.autonomy ?? false }, idleBlocked: r.actors.map { $0.brain?.idleBlocked ?? true },
                       active: care.groom.active, bookEmpty: care.groomBook.out.isEmpty && care.groomBook.homes.isEmpty && care.groomBook.autonomy.isEmpty && care.groomBook.charged == 0,
                       charged: care.groomBook.charged, inScene: care.groom.inScene,
                       spots: r.actors.map { GameCare.floorPos($0.brain!, $0.sim) })
        return (endState!, t)
    }

    func testSkipLeavesTheSameEndStateAsTheFullExitAndIsMuchShorter() throws {
        let (full, tFull) = try visit(skipAt: nil)
        let (skipped, tSkip) = try visit(skipAt: 2.0)
        XCTAssertEqual(skipped.coins, full.coins, "charged exactly once either way")
        for k in 0..<3 {          // (the room's own grime clock ticks on after the swap: a few thousandths apart, so a tolerance, not equality)
            XCTAssertLessThan(abs(skipped.dirt[k] - full.dirt[k]), 0.01); XCTAssertLessThan(skipped.dirt[k], 0.01, "clean")
            XCTAssertLessThan(abs(skipped.sparkle[k] - full.sparkle[k]), 0.02); XCTAssertGreaterThan(skipped.sparkle[k], 0.98, "shiny")
        }
        XCTAssertEqual(skipped.autonomy, full.autonomy)
        XCTAssertEqual(skipped.idleBlocked, full.idleBlocked)
        XCTAssertEqual(skipped.active, full.active)
        XCTAssertTrue(skipped.bookEmpty && full.bookEmpty, "the visit's bookkeeping is cleared")
        XCTAssertFalse(skipped.inScene)
        for (a, b) in zip(skipped.spots, full.spots) { XCTAssertLessThan(simd_length(a - b), 0.05, "back at the same line-up spot at the end: \(a) vs \(b)") }
        XCTAssertLessThan(tSkip, tFull - 8, "the skip saves most of the 12.5 s cheer (\(tSkip) vs \(tFull))")
    }

    func testSecondTapAndTapsOutsideTheRevealDoNothing() throws {
        let (twice, _) = try visit(skipAt: 1.0, presses: 3)
        let (once, _) = try visit(skipAt: 1.0, presses: 1)
        XCTAssertEqual(twice, once, "a repeat tap changes nothing (no double-apply)")
        let g = GroomTrip()
        g.skipLeave(); XCTAssertEqual(g.phase, .off)
        g.openPicker(all: [0]); g.skipLeave(); XCTAssertEqual(g.phase, .picking)
    }
}
