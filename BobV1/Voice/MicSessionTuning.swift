//
//  MicSessionTuning.swift
//  Dev-only, NON-persisted candidate fixes for the mic press / release freeze, chosen with `-MicVariant <name>[,<name>...]` (or `all`).
//  Every switch is OFF unless dev arguments are on AND the name is given, so a store build and a plain launch behave exactly as before.
//  `-MicVariant` is also the label the mic bench prints on every line.
//

import Foundation
import os

nonisolated enum MicSessionTuning {
    /// The names `-MicVariant` understands (`all` = every one of these).
    static let names = ["inFlight", "quietRoute", "armLaunched", "releaseOffMain"]

    /// Pure: the set of switches a `-MicVariant` value turns on (empty when dev arguments are off or the value is nil / unknown).
    static func parse(_ raw: String?, devArgs: Bool) -> Set<String> {
        guard devArgs, let raw, !raw.isEmpty else { return [] }
        var out = Set<String>()
        for part in raw.split(whereSeparator: { $0 == "," || $0 == "+" || $0 == " " }) {
            let p = String(part)
            if p == "all" { out.formUnion(names) }
            else if names.contains(p) { out.insert(p) }
        }
        return out
    }

    /// Read once at launch.
    static let on: Set<String> = parse(UserDefaults.standard.string(forKey: "MicVariant"), devArgs: DevArgs.enabled)
    static let inFlight = on.contains("inFlight")
    static let quietRoute = on.contains("quietRoute")
    static let armLaunched = on.contains("armLaunched")
    static let releaseOffMain = on.contains("releaseOffMain")
}

/// "A session switch (press or release) is in flight": while set, the main thread makes no call into AVAudioPlayer / AVAudioSession / the scene engine.
/// Thread-safe (set on main before the queue hop, cleared on the session queue or the task that did the switch). Latest wins: a token clears only
/// when it is still the newest, so a finishing put-back cannot clear a press queued behind it. The 1.5 s cap is computed at read time (never sticks).
nonisolated final class SessionFlight: @unchecked Sendable {
    static let shared = SessionFlight()
    static let cap = 1.5
    private let lock = NSLock()
    private var token = 0
    private var until = 0.0
    private var open = false
    init() {}

    /// A switch is about to be queued. Returns the token to end it with.
    @discardableResult
    func begin(now: Double = ProcessInfo.processInfo.systemUptime) -> Int {
        lock.lock(); defer { lock.unlock() }
        token += 1; open = true; until = now + Self.cap
        return token
    }
    /// The switch has returned (any path). Clears only when no newer switch began meanwhile.
    func end(_ t: Int) {
        lock.lock(); defer { lock.unlock() }
        if t == token { open = false }
    }
    func isSet(now: Double = ProcessInfo.processInfo.systemUptime) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return open && now < until
    }
    func reset() { lock.lock(); open = false; lock.unlock() }
}
