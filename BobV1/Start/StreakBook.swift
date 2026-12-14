//
//  StreakBook.swift
//  The daily streak: consecutive real calendar days (local time) the game was opened. The first open of a day pays a small JellyCoins reward on top of the one it earns
//  (30 on day 1, +15 a day up to 120 from day 7 on, +150 more on every 7th day). Free and Full Game players both get it. The reward is a one-line banner (GameCare+Streak.swift);
//  the numbers live here so tests can run them. Date-safe: days are calendar ordinals (no Date <= / >= anywhere), and a clock moved back never pays twice.
//

import Foundation

nonisolated enum StreakBook {
    static let key = "Jelbies.streak.v1"          // ["last": calendar day ordinal of the last claim, "n": the streak now, "best": the best streak]

    struct Record: Equatable { var last: Int; var current: Int; var best: Int }
    struct Claim: Equatable { let day: Int; let coins: Int; let bonus: Bool }

    /// The local calendar day as one number (days since the calendar's era start).
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> Int { calendar.ordinality(of: .day, in: .era, for: date) ?? 0 }

    static func read(_ d: UserDefaults = .standard) -> Record? {
        guard let m = d.dictionary(forKey: key), let last = m["last"] as? Int, let n = m["n"] as? Int else { return nil }
        return Record(last: last, current: max(n, 0), best: max(m["best"] as? Int ?? n, n))
    }
    private static func write(_ r: Record, _ d: UserDefaults) { d.set(["last": r.last, "n": r.current, "best": r.best], forKey: key) }

    /// The coins for streak day `n`: 30 + 15 x (n - 1), at most 120, and +150 on every 7th day.
    static func coins(day n: Int) -> Int {
        let base = min(30 + 15 * (max(n, 1) - 1), 120)
        return base + (n > 0 && n % 7 == 0 ? 150 : 0)
    }

    /// The very first streak (a save with no streak record yet) waits for this much foreground play in total since the game began (PlayTime.streakSeconds, summed across sessions, restarted by New Game).
    static let firstStreakPlaySeconds: TimeInterval = 600
    /// Every later day: this long at home (the room up and ready) in the current launch, so the line never pops the instant the app opens.
    static let homeSecondsBeforeLine: TimeInterval = 60
    /// May the streak line be offered now? First streak: 10 minutes of total play. Later days: at least 1 minute at home since launch. (The readiness gate in GameCare+Streak.swift applies on top.)
    static func mayOffer(hasRecord: Bool, totalPlaySeconds: TimeInterval, homeSecondsThisLaunch: TimeInterval) -> Bool {
        hasRecord ? homeSecondsThisLaunch >= homeSecondsBeforeLine : totalPlaySeconds >= firstStreakPlaySeconds
    }

    /// What the first open of a new day would do (nothing is written). nil = nothing to pay: the same day again, or a clock moved back (no claim).
    static func peek(now: Date = Date(), calendar: Calendar = .current, _ d: UserDefaults = .standard) -> (record: Record, claim: Claim)? {
        let today = dayKey(now, calendar: calendar)
        guard today > 0 else { return nil }
        var r = read(d) ?? Record(last: 0, current: 0, best: 0)
        guard today > r.last else { return nil }
        r.current = (r.last > 0 && today == r.last + 1) ? r.current + 1 : 1          // a missed day starts over at 1 (the best stays)
        r.best = max(r.best, r.current)
        r.last = today
        return (r, Claim(day: r.current, coins: coins(day: r.current), bonus: r.current % 7 == 0))
    }

    /// The first open of a new day: moves the record on and returns what to pay (nil as in `peek`).
    /// `ready` false (the welcome gift or the home tour is still going, the room is not up) changes nothing at all.
    static func claim(ready: Bool, now: Date = Date(), calendar: Calendar = .current, _ d: UserDefaults = .standard) -> Claim? {
        guard ready, let p = peek(now: now, calendar: calendar, d) else { return nil }
        write(p.record, d)
        return p.claim
    }

    /// Dev aid (`-StreakDay N`): the record as if the last N - 1 days were all played up to yesterday, so the next claim is day N.
    static func seed(day n: Int, now: Date = Date(), calendar: Calendar = .current, _ d: UserDefaults = .standard) {
        let today = dayKey(now, calendar: calendar)
        let best = max(read(d)?.best ?? 0, n)
        write(Record(last: today - 1, current: max(n - 1, 0), best: best), d)
    }

    static func days(_ n: Int) -> String { "\(n) \(n == 1 ? "day" : "days")" }
}
