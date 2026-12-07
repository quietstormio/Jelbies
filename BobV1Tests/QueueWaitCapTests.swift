//
//  QueueWaitCapTests.swift
//  The queue-wait samples nobody drains (store build: PerfMeter is off) stop growing at 4096; a window the PerfLog reads is far smaller, so its line is unchanged.
//

import XCTest
@testable import BobV1

final class QueueWaitCapTests: XCTestCase {
    func testSamplesNeverExceedTheCapNoMatterHowManyFramesArrive() {
        let q = QueueWaitStats()
        var worst = 0
        for i in 0..<20_000 { q.add(gpuWait: 0.001 + Double(i % 7) * 0.0001, kernelWait: 0.002); worst = max(worst, q.sampleCount) }
        XCTAssertLessThanOrEqual(worst, QueueWaitStats.maxSamples)
        XCTAssertEqual(QueueWaitStats.maxSamples, 4096)
        XCTAssertGreaterThan(q.sampleCount, 0)
    }

    func testAPerfLogSizedWindowIsReportedExactlyAsBefore() {
        let q = QueueWaitStats()
        XCTAssertEqual(q.take(), "", "nothing yet")
        for i in 0..<600 { q.add(gpuWait: Double(i) * 0.00001, kernelWait: Double(i) * 0.00002) }
        XCTAssertEqual(q.sampleCount, 600)
        let g = (0..<600).map { Double($0) * 0.00001 * 1000 }.sorted(), k = (0..<600).map { Double($0) * 0.00002 * 1000 }.sorted()
        func s(_ x: [Double]) -> String { String(format: "%.1f/%.1f/%.1f", x.reduce(0, +) / Double(x.count), x[min(x.count - 1, Int(Double(x.count) * 0.95))], x.last!) }
        XCTAssertEqual(q.take(), "qwait[commit->gpuStart \(s(g)) commit->kernelStart \(s(k)) ms mean/p95/max]")
        XCTAssertEqual(q.sampleCount, 0, "take() drains")
    }
}
