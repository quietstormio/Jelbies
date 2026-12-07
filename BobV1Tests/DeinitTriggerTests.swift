//
//  DeinitTriggerTests.swift
//  Experiment: which ways of making the LAST release of a main-actor class abort on the iOS 26.2 runtime when its deinit is ISOLATED
//  (the compiler routes it through swift_task_deinitOnExecutor)? One method per way so each can be run in its own xcodebuild call
//  (an abort kills the test host). Methods that are expected to abort on some runtimes are skipped unless DEINIT_PROBE=1
//  (pass TEST_RUNNER_DEINIT_PROBE=1 to xcodebuild). PlainProbe (nonisolated deinit) is the control and always runs.
//  Ways: A main thread, synchronous, no task. B main thread inside a synchronous TaskLocal.withValue. C off the main thread, no task (Thread).
//  D inside Task.detached. E on the main actor inside a Task. Each way asserts it really was inside / outside a task, and drains the
//  main queue afterwards so a deinit that hops to the main actor has run before the test ends.
//

import XCTest
import Darwin
@testable import BobV1

@MainActor final class IsolatedProbe { var n = 0; isolated deinit { } }
@MainActor final class PlainProbe { var n = 0; nonisolated deinit { } }

private enum ProbeLocal { @TaskLocal static var marker = 0 }

private final class ProbeBox: @unchecked Sendable {
    var value: AnyObject?
    init(_ v: AnyObject) { value = v }
}

private let reps = 20
private func inTask() -> Bool { withUnsafeCurrentTask { $0 != nil } }

@MainActor private func wayA(_ tc: XCTestCase, _ make: @MainActor () -> AnyObject) {
    XCTAssertTrue(Thread.isMainThread); XCTAssertFalse(inTask())
    for _ in 0..<reps { let b = ProbeBox(make()); b.value = nil }
}
@MainActor private func wayB(_ tc: XCTestCase, _ make: @MainActor () -> AnyObject) {
    XCTAssertTrue(Thread.isMainThread); XCTAssertFalse(inTask())
    for _ in 0..<reps {
        let b = ProbeBox(make())
        ProbeLocal.$marker.withValue(7) { XCTAssertFalse(inTask()); b.value = nil }
    }
}
@MainActor private func wayC(_ tc: XCTestCase, _ make: @MainActor () -> AnyObject) {
    for _ in 0..<reps {
        let b = ProbeBox(make())
        let done = tc.expectation(description: "off-main release")
        let t = Thread {
            XCTAssertFalse(Thread.isMainThread); XCTAssertFalse(inTask())
            b.value = nil
            DispatchQueue.main.async { done.fulfill() }          // queued after any hop the deinit asked for
        }
        t.start()
        tc.wait(for: [done], timeout: 10)
    }
}
@MainActor private func wayD(_ tc: XCTestCase, _ make: @MainActor () -> AnyObject) async {
    for _ in 0..<reps {
        let b = ProbeBox(make())
        await Task.detached { XCTAssertTrue(inTask()); b.value = nil }.value
    }
    await MainActor.run {}
    try? await Task.sleep(nanoseconds: 50_000_000)
}
@MainActor private func wayE(_ tc: XCTestCase, _ make: @MainActor () -> AnyObject) async {
    for _ in 0..<reps {
        let b = ProbeBox(make())
        await Task { @MainActor in XCTAssertTrue(inTask()); XCTAssertTrue(Thread.isMainThread); b.value = nil }.value
    }
}

/// When a probe is expected to abort, print the crashing thread's frames to stderr first (a simulator abort leaves no crash report here).
private func installAbortTrace() {
    signal(SIGABRT) { _ in
        withUnsafeTemporaryAllocation(of: UnsafeMutableRawPointer?.self, capacity: 64) { buf in
            let n = backtrace(buf.baseAddress!, 64)
            let hdr = "DEINIT-PROBE-BACKTRACE\n"
            _ = hdr.withCString { write(2, $0, strlen($0)) }
            backtrace_symbols_fd(buf.baseAddress!, n, 2)
        }
        signal(SIGABRT, SIG_DFL)
        abort()
    }
}

final class DeinitTriggerTests: XCTestCase {
    override func setUp() {
        super.setUp()
        if ProcessInfo.processInfo.environment["DEINIT_PROBE"] == "1" { installAbortTrace() }
    }
    private func gate() throws { try XCTSkipUnless(ProcessInfo.processInfo.environment["DEINIT_PROBE"] == "1") }
    @MainActor func testIsolated_A_mainSync() throws {
        try gate()
        wayA(self) { IsolatedProbe() }
    }
    @MainActor func testIsolated_B_taskLocalSync() throws {
        try gate()
        wayB(self) { IsolatedProbe() }
    }
    @MainActor func testIsolated_C_offMainNoTask() throws {
        try gate()
        wayC(self) { IsolatedProbe() }
    }
    @MainActor func testIsolated_D_detachedTask() async throws {
        try gate()
        await wayD(self) { IsolatedProbe() }
    }
    @MainActor func testIsolated_E_mainActorTask() async throws {
        try gate()
        await wayE(self) { IsolatedProbe() }
    }
    @MainActor func testPlain_A_mainSync() throws {
        wayA(self) { PlainProbe() }
    }
    @MainActor func testPlain_B_taskLocalSync() throws {
        wayB(self) { PlainProbe() }
    }
    @MainActor func testPlain_C_offMainNoTask() throws {
        wayC(self) { PlainProbe() }
    }
    @MainActor func testPlain_D_detachedTask() async throws {
        await wayD(self) { PlainProbe() }
    }
    @MainActor func testPlain_E_mainActorTask() async throws {
        await wayE(self) { PlainProbe() }
    }
    @MainActor func testTipBook_A_mainSync() throws {
        try gate()
        wayA(self) { TipBook() }
    }
    @MainActor func testTipBook_B_taskLocalSync() throws {
        try gate()
        wayB(self) { TipBook() }
    }
    @MainActor func testTipBook_C_offMainNoTask() throws {
        try gate()
        wayC(self) { TipBook() }
    }
    @MainActor func testTipBook_D_detachedTask() async throws {
        try gate()
        await wayD(self) { TipBook() }
    }
    @MainActor func testTipBook_E_mainActorTask() async throws {
        try gate()
        await wayE(self) { TipBook() }
    }
    @MainActor func testLobbyHint_A_mainSync() throws {
        try gate()
        wayA(self) { LobbyHint() }
    }
    @MainActor func testLobbyHint_B_taskLocalSync() throws {
        try gate()
        wayB(self) { LobbyHint() }
    }
    @MainActor func testLobbyHint_C_offMainNoTask() throws {
        try gate()
        wayC(self) { LobbyHint() }
    }
    @MainActor func testLobbyHint_D_detachedTask() async throws {
        try gate()
        await wayD(self) { LobbyHint() }
    }
    @MainActor func testLobbyHint_E_mainActorTask() async throws {
        try gate()
        await wayE(self) { LobbyHint() }
    }
    @MainActor func testIntroFlow_A_mainSync() throws {
        try gate()
        wayA(self) { IntroFlow() }
    }
    @MainActor func testIntroFlow_B_taskLocalSync() throws {
        try gate()
        wayB(self) { IntroFlow() }
    }
    @MainActor func testIntroFlow_C_offMainNoTask() throws {
        try gate()
        wayC(self) { IntroFlow() }
    }
    @MainActor func testIntroFlow_D_detachedTask() async throws {
        try gate()
        await wayD(self) { IntroFlow() }
    }
    @MainActor func testIntroFlow_E_mainActorTask() async throws {
        try gate()
        await wayE(self) { IntroFlow() }
    }
    @MainActor func testStoryEventStore_A_mainSync() throws {
        try gate()
        wayA(self) { StoryEventStore() }
    }
    @MainActor func testStoryEventStore_B_taskLocalSync() throws {
        try gate()
        wayB(self) { StoryEventStore() }
    }
    @MainActor func testStoryEventStore_C_offMainNoTask() throws {
        try gate()
        wayC(self) { StoryEventStore() }
    }
    @MainActor func testStoryEventStore_D_detachedTask() async throws {
        try gate()
        await wayD(self) { StoryEventStore() }
    }
    @MainActor func testStoryEventStore_E_mainActorTask() async throws {
        try gate()
        await wayE(self) { StoryEventStore() }
    }
}
