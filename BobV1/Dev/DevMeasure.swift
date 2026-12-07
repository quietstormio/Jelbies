//
//  DevMeasure.swift
//  The one switch behind the owner's "measuring" phone build: in a Release DEVICE build made with JELBIES_DEV_ARGS (scripts/phone-install.sh)
//  the frame meter (PerfMeter) and the mic press trace (MicTrace, timings only) record during normal play with no launch arguments.
//  Off everywhere else: the App Store build (no JELBIES_DEV_ARGS), Debug, the simulator and unit tests. A launch passing `-PerfLog 0` turns it off
//  for that launch; the SAVED "PerfLog" value cannot (it is already false on the phone). Nothing a player sees, hears or feels changes.
//

import Foundation

nonisolated enum DevMeasure {
    /// The pure rule. `argument` = this launch's `-PerfLog` value from the argument domain (nil when not passed).
    static func defaultOn(devArgsCondition: Bool, isSimulator: Bool, isDebug: Bool, isTestHost: Bool, argument: Any?) -> Bool {
        guard devArgsCondition, !isSimulator, !isDebug, !isTestHost else { return false }
        if let a = argument, !truthy(a) { return false }
        return true
    }

    /// `-PerfLog 0` / `NO` / `false` (as a string or a number) reads as an explicit off.
    static func truthy(_ a: Any) -> Bool {
        if let n = a as? NSNumber { return n.boolValue }
        if let s = a as? String { return !["0", "no", "false", "off", ""].contains(s.lowercased()) }
        return true
    }

    /// This launch's `-PerfLog` value, from the argument domain only (never the stored value).
    static var launchArgument: Any? { UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["PerfLog"] }

    static let isTestHost: Bool = NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// True only in the owner's measuring phone build (decided once at launch).
    static let enabled: Bool = {
        #if JELBIES_DEV_ARGS
        let cond = true
        #else
        let cond = false
        #endif
        #if targetEnvironment(simulator)
        let sim = true
        #else
        let sim = false
        #endif
        #if DEBUG
        let dbg = true
        #else
        let dbg = false
        #endif
        return defaultOn(devArgsCondition: cond, isSimulator: sim, isDebug: dbg, isTestHost: isTestHost, argument: launchArgument)
    }()
}
