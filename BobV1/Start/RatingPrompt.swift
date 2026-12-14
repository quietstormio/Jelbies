//
//  RatingPrompt.swift
//  The App Store rating request: asked at most once per app version, only at home, after the player has really played, at a happy moment
//  (a cuddle with hearts, or home after a race / Show win) followed by ~3 s of calm. The system decides whether anything shows
//  (Apple limits it to 3 times a year); there is no pre-question and no reward. GameScreen calls `requestReview` (SwiftUI environment action).
//

import Foundation

/// The pure rules (tests call these with plain values).
nonisolated enum RatingRules {
    static let minDays = 2
    static let minSeconds: TimeInterval = 3 * 3600
    static let minSessions = 5
    static let minGapDays = 120
    static let calmSeconds: TimeInterval = 3
    /// A happy moment stays usable this long (a menu opened right after a win just delays the ask).
    static let armedSeconds: TimeInterval = 90

    static func eligible(days: Int, seconds: TimeInterval, sessions: Int, askedVersion: String?, askedAt: Date?, version: String, now: Date) -> Bool {
        guard days >= minDays, seconds >= minSeconds, sessions >= minSessions else { return false }
        if askedVersion == version { return false }
        if let askedAt, now.timeIntervalSince(askedAt) < Double(minGapDays) * 86_400 { return false }
        return true
    }

    /// Everything that must be quiet: in the home room and nothing else open / running.
    struct Scene: Equatable {
        var home = true               // the room (no Town / Shop / Spring / Park / race / Show / volley / café / groomer)
        var active = true             // scene phase .active, no cover
        var overlayOpen = false       // card, menu, sheet, tip, tour, tutorial, purchase sheet, photo mode, settings
        var micOpen = false           // voice / mic listening
        var busy = false              // meal, bath, play mode, close-up, night skip, arranging
    }
    static func calm(_ s: Scene) -> Bool { s.home && s.active && !s.overlayOpen && !s.micOpen && !s.busy }
}

@MainActor
final class RatingPrompt {
    static let shared = RatingPrompt()
    nonisolated static let daysKey = "Jelbies.rating.days.v1"
    nonisolated static let sessionsKey = "Jelbies.rating.sessions.v1"
    nonisolated static let versionKey = "Jelbies.rating.askedVersion.v1"
    nonisolated static let dateKey = "Jelbies.rating.askedAt.v1"

    private let defaults: UserDefaults
    private let play: PlayTime
    var now: () -> Date = { Date() }
    var version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    /// `-RatingPromptNow 1` (dev arguments only): always eligible, however often.
    var forced: Bool { DevArgs.enabled && UserDefaults.standard.integer(forKey: "RatingPromptNow") != 0 }

    private var armedAt: Date?
    private var calmSince: Date?

    init(defaults: UserDefaults = .standard, play: PlayTime = .shared) { self.defaults = defaults; self.play = play }
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime)

    // MARK: counters

    private func dayString(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
    var daysPlayed: Int { (defaults.stringArray(forKey: Self.daysKey) ?? []).count }
    var sessions: Int { defaults.integer(forKey: Self.sessionsKey) }
    /// Once per launch.
    func noteLaunch() { defaults.set(sessions + 1, forKey: Self.sessionsKey); noteDay() }
    /// Each foreground (a new calendar day counts even in a long-lived session).
    func noteDay() {
        let s = dayString(now())
        var days = defaults.stringArray(forKey: Self.daysKey) ?? []
        guard !days.contains(s) else { return }
        days.append(s)
        defaults.set(Array(days.suffix(30)), forKey: Self.daysKey)
    }

    var eligible: Bool {
        if forced { return true }
        let at = defaults.object(forKey: Self.dateKey) == nil ? nil : Date(timeIntervalSince1970: defaults.double(forKey: Self.dateKey))
        return RatingRules.eligible(days: daysPlayed, seconds: play.totalSeconds(now: now()), sessions: sessions,
                                    askedVersion: defaults.string(forKey: Self.versionKey), askedAt: at, version: version, now: now())
    }

    // MARK: the moment

    /// A happy moment happened (hearts from a cuddle; home after a race / Show win). Ignored unless eligible.
    func noteHappy() { if eligible { armedAt = now() } }
    var armed: Bool { armedAt.map { now().timeIntervalSince($0) <= RatingRules.armedSeconds } ?? false }

    /// Called ~2 times a second by the room. True exactly once: when armed, eligible, and calm for 3 s in a row. Records the ask.
    func tick(_ scene: RatingRules.Scene) -> Bool {
        guard armed, eligible else { calmSince = nil; if !armed { armedAt = nil }; return false }
        guard RatingRules.calm(scene) else { calmSince = nil; return false }
        let t = now()
        if calmSince == nil { calmSince = t; return false }
        guard t.timeIntervalSince(calmSince!) >= RatingRules.calmSeconds else { return false }
        recordAsked()
        return true
    }

    func recordAsked() {
        defaults.set(version, forKey: Self.versionKey)
        defaults.set(now().timeIntervalSince1970, forKey: Self.dateKey)
        armedAt = nil; calmSince = nil
    }
}
