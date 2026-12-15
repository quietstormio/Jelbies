//
//  PremiumBannerDock.swift
//  The Shop's premium entry can be closed: the big banner goes away for good and a small "Premium packs" pill sits at the very bottom of the item list instead.
//  `PremiumBannerRule` is the pure rule (the banner is back only when a pack was released after it was closed); `PremiumBannerStore` keeps the list of pack slugs
//  in UserDefaults (never in the game save); `PremiumSmallEntry` is the pill.
//

import SwiftUI

/// Pure logic: which entry the Shop shows. The small pill is ALWAYS there; the big banner is a later nudge.
nonisolated enum PremiumBannerRule {
    /// The one tuning knob: foreground play time after which the big banner may show (it also may from the second calendar day on).
    static let playedThreshold: TimeInterval = 30 * 60

    /// "Played a while": enough foreground time, or first played on an earlier calendar day than `now`.
    static func playedAWhile(seconds: TimeInterval, firstPlayed: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        if seconds >= playedThreshold { return true }
        if let firstPlayed, !calendar.isDate(firstPlayed, inSameDayAs: now) { return true }
        return false
    }
    /// Closed for the current pack set: it was closed and no pack exists now that was not there then.
    static func closedForCurrent(closedWith closed: [String]?, current: [String]) -> Bool {
        guard let closed else { return false }
        return Set(current).isSubset(of: Set(closed))
    }
    /// The big banner: played a while AND not closed for the current packs.
    static func bannerVisible(played: Bool, closedWith closed: [String]?, current: [String]) -> Bool {
        played && !closedForCurrent(closedWith: closed, current: current)
    }
    /// The small pill: always.
    static let pillVisible = true
}

/// Foreground play time (summed across sessions) and the first-played date, in UserDefaults.
nonisolated final class PlayTime: @unchecked Sendable {
    static let shared = PlayTime()
    static let secondsKey = "Jelbies.foregroundSeconds.v1"
    static let firstKey = "Jelbies.firstPlayed.v1"
    private let defaults: UserDefaults
    private var activeSince: Date?
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Once per launch, early: the first-played date, written only the first time. A save that already exists then (an older build's) is "long ago" whatever its last-on-screen
    /// date says, so a long-time player sees the banner on the first Shop visit after the update; a launch with no save yet records "now".
    func bootstrap(now: Date = Date(), hasSave: Bool) {
        guard defaults.object(forKey: Self.firstKey) == nil else { return }
        defaults.set((hasSave ? Date.distantPast : now).timeIntervalSince1970, forKey: Self.firstKey)
    }
    var firstPlayed: Date? { defaults.object(forKey: Self.firstKey) == nil ? nil : Date(timeIntervalSince1970: defaults.double(forKey: Self.firstKey)) }
    /// The daily streak's own play seconds since the game (or the last New Game) began. Separate from `secondsKey` (which the Shop banner and the rating prompt use), so New Game restarts only this one.
    static let streakKey = "Jelbies.streakForegroundSeconds.v1"
    private var streakActiveSince: Date?
    func becameActive(now: Date = Date()) { if activeSince == nil { activeSince = now }; if streakActiveSince == nil { streakActiveSince = now } }
    func leftForeground(now: Date = Date()) {
        if let t = streakActiveSince { streakActiveSince = nil; defaults.set(defaults.double(forKey: Self.streakKey) + max(now.timeIntervalSince(t), 0), forKey: Self.streakKey) }
        guard let t = activeSince else { return }
        activeSince = nil
        defaults.set(defaults.double(forKey: Self.secondsKey) + max(now.timeIntervalSince(t), 0), forKey: Self.secondsKey)
    }
    func streakSeconds(now: Date = Date()) -> TimeInterval {
        defaults.double(forKey: Self.streakKey) + (streakActiveSince.map { max(now.timeIntervalSince($0), 0) } ?? 0)
    }
    /// New Game: the streak's play clock starts again from zero (the stored total is gone with the wiped save; the session already running must not count).
    func resetStreakClock(now: Date = Date()) {
        defaults.removeObject(forKey: Self.streakKey)
        if streakActiveSince != nil { streakActiveSince = now }
    }
    func totalSeconds(now: Date = Date()) -> TimeInterval {
        defaults.double(forKey: Self.secondsKey) + (activeSince.map { max(now.timeIntervalSince($0), 0) } ?? 0)
    }
}

/// The remembered list (UserDefaults; tests point it at a private suite).
nonisolated struct PremiumBannerStore {
    static let key = "PremiumBannerClosedSlugs.v1"
    let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var closedSlugs: [String]? { defaults.stringArray(forKey: Self.key) }
    /// Closing records the packs that exist right now.
    func close(current: [String]) { defaults.set(current, forKey: Self.key) }
    func reset() { defaults.removeObject(forKey: Self.key) }

    /// The live answer, read when the Shop opens (never while the player browses).
    func bannerVisible(current: [String], play: PlayTime = .shared, now: Date = Date()) -> Bool {
        PremiumBannerRule.bannerVisible(played: Self.played(play, now: now), closedWith: closedSlugs, current: current)
    }
    static func played(_ play: PlayTime, now: Date) -> Bool {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.object(forKey: "PremiumBannerPlayed") != nil { return UserDefaults.standard.integer(forKey: "PremiumBannerPlayed") != 0 }          // capture / test aid: -PremiumBannerPlayed 1|0
        #endif
        return PremiumBannerRule.playedAWhile(seconds: play.totalSeconds(now: now), firstPlayed: play.firstPlayed, now: now)
    }

    /// The live list.
    static var liveSlugs: [String] { Packs.all.map(\.slug) }
    /// Simulator capture aid: `-PremiumBannerReset 1` forgets the closed state at launch.
    static func applyCaptureReset() {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "PremiumBannerReset") { PremiumBannerStore().reset() }
        #endif
    }
}

/// The small entry at the very bottom of the Shop's list.
struct PremiumSmallEntry: View {
    var sc: CGFloat = 1
    var onOpen: (CGPoint) -> Void

    @State private var frame: CGRect = .zero
    private let shape = Capsule()

    var body: some View {
        VStack(spacing: 4 * sc) {
            HStack(spacing: 6 * sc) {
                Image(systemName: "sparkles").font(.system(size: 14 * sc, weight: .black)).foregroundStyle(Lux.gold)
                Text("Premium Packs").font(Lux.font(14 * sc, .heavy)).foregroundStyle(Lux.cream).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16 * sc)
            .frame(minHeight: 40 * sc)
            .background(shape.fill(LinearGradient(colors: [Lux.plum, Lux.midnight], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(Lux.gold, lineWidth: 1))
            .shadow(color: Lux.gold.opacity(0.35), radius: 6)
            .frame(minHeight: 44 * sc)
            .contentShape(Rectangle())
            .background(GeometryReader { g in Color.clear.onAppear { frame = g.frame(in: .global) }.onChange(of: g.frame(in: .global)) { _, f in frame = f } })
            .onTapGesture(coordinateSpace: .global) { p in onOpen(p) }
            Text("Costs Real Money").font(SK.font(11 * sc, .semibold)).foregroundStyle(SK.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 16 * sc).padding(.bottom, 24 * sc)
        .accessibilityElement(children: .ignore).accessibilityLabel("Premium packs. Costs real money.")
        .accessibilityAddTraits(.isButton).accessibilityIdentifier("premium-entry-small")
        .accessibilityAction { onOpen(CGPoint(x: frame.midX, y: frame.midY)) }
    }
}
