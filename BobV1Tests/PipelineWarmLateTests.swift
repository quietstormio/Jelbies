//
//  PipelineWarmLateTests.swift
//  After MelonPipelines.warm(), the scene tour (every species, plain / bath / jersey) must compile no pipeline (perf-misc-r1).
//

import XCTest
@testable import BobV1

@MainActor
final class PipelineWarmLateTests: XCTestCase {
    func testNoCompilesAfterWarmUp() throws {
        UserDefaults.standard.set(1, forKey: "FibreLUT")
        defer { UserDefaults.standard.removeObject(forKey: "FibreLUT") }
        MelonPipelines.warm()
        // control: with the warm set forgotten the tour lists every lazily requested pipeline key (the shipped game's set)
        MelonPipelines.forgetSharedForTests()
        MelonPipelines.lateKeys = []
        try PipelineWarmFramesTests().tour { _, _ in }
        print("[pipeline-late] CONTROL keys the tour requests (without the warm set): \(MelonPipelines.lateKeys)")
        XCTAssertFalse(MelonPipelines.lateKeys.isEmpty)
        // the warm set: rebuilt, then the same tour builds nothing
        UserDefaults.standard.set(1, forKey: "FibreLUT")          // (the tour clears it when it ends)
        MelonPipelines.forgetSharedForTests()
        MelonPipelines.warm()
        MelonPipelines.lateKeys = []
        try PipelineWarmFramesTests().tour { _, _ in }
        print("[pipeline-late] keys built after warm-up: \(MelonPipelines.lateKeys)")
        XCTAssertEqual(MelonPipelines.lateKeys, [])
    }
}
