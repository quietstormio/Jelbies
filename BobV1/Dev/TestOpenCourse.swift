//
//  TestOpenCourse.swift
//  track-course6-r1 (2026-12-05). PHONE-ONLY TEST UNLOCK, the same mechanism as TestAllSpecies: while `enabled`, ONLY the Whirlpool (the sixth Jelly Race course) is open for every Jelmiko
//  without a Tsunami win: the lobby card is open, it can be picked and RaceFlow.begin accepts it. Every other course keeps its real rule (a win on the course below).
//  Flag off = exactly the shipping rule (a win on Tsunami opens the Whirlpool).
//
//  REMOVE BEFORE APP STORE: delete this file and its uses (CourseProgress.unlocked(_:) / unlocked(_:runner:trophies:) / highestOpen in Race/RaceCourse.swift).
//

import Foundation

nonisolated enum TestOpenCourse {          // REMOVE BEFORE APP STORE
    /// REMOVE BEFORE APP STORE. On for the owner's phone build. Under XCTest it starts off (so the existing suites see the shipping rule); tests flip it explicitly.
    nonisolated(unsafe) static var enabled: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil && !captureOff          // REMOVE BEFORE APP STORE
    /// Capture aid (simulator only): `-TestOpenCourseOff 1` shows the release state (flag off) in a real-app capture.
    private static var captureOff: Bool {          // REMOVE BEFORE APP STORE
        #if targetEnvironment(simulator)
        return UserDefaults.standard.bool(forKey: "TestOpenCourseOff")          // REMOVE BEFORE APP STORE
        #else
        return false          // REMOVE BEFORE APP STORE
        #endif
    }

    /// The one course the flag opens (REMOVE BEFORE APP STORE).
    static func opens(_ tier: CourseTier) -> Bool { enabled && tier == .whirlpool }          // REMOVE BEFORE APP STORE
}
