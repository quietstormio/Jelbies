//
//  RareOffers.swift
//  The Jelly Spring's rare colour stays for a FULL DAY once the player has first seen it (owner 2026-12-01). The seed stays per calendar day (4%, JellyVariantBook.offer), but the
//  first time anything asks about a rare day (the Spring opening, or the room checking whether to say so) a 24-hour window starts for that species and is saved; the offer then
//  lasts until the window ends, across midnight, and a seed that already had its window never starts a second one. Pure functions of (now, defaults), so tests drive the clock.
//  The notice that says "a rare colour is at the Spring" lives in GameCare+RareNotice.swift and uses this file's answers.
//

import Foundation

nonisolated enum RareOffers {
    static let length: TimeInterval = 24 * 3600
    static let key = "SpringRare.v1", notifiedKey = "SpringRare.notified.v1"

    struct Record: Codable, Equatable { var day: Int; var start: Double }

    static func records(_ d: UserDefaults = .standard) -> [String: Record] {
        guard let data = d.data(forKey: key), let r = try? JSONDecoder().decode([String: Record].self, from: data) else { return [:] }
        return r
    }
    private static func save(_ r: [String: Record], _ d: UserDefaults) { if let data = try? JSONEncoder().encode(r) { d.set(data, forKey: key) } }

    /// The running window of `species` at `now`, if any (no side effects).
    static func window(species: Int, now: Date = Date(), _ d: UserDefaults = .standard) -> (start: Date, end: Date)? {
        guard let r = records(d)[String(species)] else { return nil }
        let start = Date(timeIntervalSinceReferenceDate: r.start)
        let end = start.addingTimeInterval(length)
        return now.timeIntervalSinceReferenceDate < end.timeIntervalSinceReferenceDate && now.timeIntervalSinceReferenceDate >= start.timeIntervalSinceReferenceDate ? (start, end) : nil
    }

    /// The rare colour on offer for `species` right now, or nil. Starts (and saves) a 24-hour window the first time today's seed is rare; a running window keeps the offer past midnight.
    @discardableResult
    static func offer(species: Int, now: Date = Date(), calendar: Calendar = .current, _ d: UserDefaults = .standard) -> JellyVariant? {
        guard (0...3).contains(species) else { return nil }
        if window(species: species, now: now, d) != nil { return JellyVariantBook.exclusives[species] }
        let today = JellyVariantBook.dayKey(now, calendar: calendar)
        var recs = records(d)
        if recs[String(species)]?.day != today, JellyVariantBook.offer(species: species, dayKey: today) != nil {
            recs[String(species)] = Record(day: today, start: now.timeIntervalSinceReferenceDate)
            save(recs, d)
            return JellyVariantBook.exclusives[species]
        }
        return nil
    }

    /// The species with a rare colour on offer now (in order).
    static func onOffer(now: Date = Date(), calendar: Calendar = .current, _ d: UserDefaults = .standard) -> [Int] {
        (0...3).filter { offer(species: $0, now: now, calendar: calendar, d) != nil }
    }
    static func anyOnOffer(now: Date = Date(), calendar: Calendar = .current, _ d: UserDefaults = .standard) -> Bool { !onOffer(now: now, calendar: calendar, d).isEmpty }

    /// Seconds left of the offer (nil = none), for the Spring card's small "ends in 5 h".
    static func timeLeft(species: Int, now: Date = Date(), _ d: UserDefaults = .standard) -> TimeInterval? {
        window(species: species, now: now, d).map { $0.end.timeIntervalSince(now) }
    }
    /// "ends in 5 h" / "ends in 40 min".
    static func endsText(_ left: TimeInterval) -> String {
        let m = Int((left / 60).rounded(.up))
        return m >= 90 ? "ends in \((m + 30) / 60) h" : "ends in \(max(m, 1)) min"
    }

    // MARK: the notice

    /// What the room says, and for whom: the species whose rare colour is on offer, the player can pay in full (the original price + the rare surcharge, from AdoptionPrice) and can place
    /// (home or Camp has room), and who has not been told about THIS window yet. nil = nothing to say.
    static func noticeCandidate(coins: Int, home: Int, camp: Int, now: Date = Date(), calendar: Calendar = .current, _ d: UserDefaults = .standard) -> Int? {
        guard let price = AdoptionPrice.next(home: home, camp: camp, rare: true), price > 0 else { return nil }
        guard coins >= price else { return nil }
        let told = notified(d)
        for s in onOffer(now: now, calendar: calendar, d) {
            guard let w = window(species: s, now: now, d) else { continue }
            if told[String(s)] != w.start.timeIntervalSinceReferenceDate { return s }
        }
        return nil
    }
    static func markNotified(species: Int, now: Date = Date(), _ d: UserDefaults = .standard) {
        guard let w = window(species: species, now: now, d) else { return }
        var t = notified(d); t[String(species)] = w.start.timeIntervalSinceReferenceDate
        if let data = try? JSONEncoder().encode(t) { d.set(data, forKey: notifiedKey) }
    }
    private static func notified(_ d: UserDefaults) -> [String: Double] {
        guard let data = d.data(forKey: notifiedKey), let t = try? JSONDecoder().decode([String: Double].self, from: data) else { return [:] }
        return t
    }
    /// "A rare Deep Sea Blue is at the Jelly Spring today!"
    static func noticeText(species: Int) -> String {
        guard (0...3).contains(species) else { return "" }
        return "A rare \(JellyVariantBook.exclusives[species].displayTitle) \(SpeciesInfo.of(species).name) is at the Jelly Spring!"
    }
}
