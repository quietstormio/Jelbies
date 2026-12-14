//
//  GameCare+Streak.swift
//  The daily streak message (model and numbers: Start/StreakBook.swift). Checked about once a REAL second from the room's step (wall clock, so a slow frame rate never stretches the waits). The first open of a day, once the room is up and the welcome gift / home tour
//  are over, posts ONE line on the game's message bar (GameMessageCenter, the same slim pill as the rare-colour notice): "Day N streak! +X JellyCoins" with a flame. It is a message, not an instruction,
//  so it is never a big tip card (see docs/UI_MESSAGES.md). The day is claimed and paid at the moment the line APPEARS on the bar (the bar's own `onShown`), through the wallet's own earn path
//  (the coin sound and the jump for joy) with a success haptic, so a line that never comes up (a cover, a page in front, landscape, the app closed) costs the player nothing: the next check offers it again.
//  If the rare notice (or any line) is up, the streak line queues behind it; the bar never stacks two.
//

import Foundation
import UIKit

extension GameCare {
    static let streakIdentifier = "streak-day"
    /// The streak line stays up at least this long (counted from when it is shown), so the reward can be read (the usual 2.5-4 s line is too quick for it).
    static let streakLineSeconds: TimeInterval = 5

    /// The one line: "Day 3 streak! +40 JellyCoins".
    nonisolated static func streakText(day: Int, coins: Int) -> String { "Day \(day) streak! +\(coins) JellyCoins" }

    /// Posts the streak line on the message bar; `onShown` runs once, when it is actually on the bar (pay then). A line already up or waiting is not posted twice.
    @MainActor @discardableResult
    static func postStreakMessage(day: Int, coins: Int, center: GameMessageCenter = .shared, onShown: @escaping () -> Void) -> Bool {
        // capture aid (dev arguments only): `-StreakHold 1` keeps the line up until it is dismissed (the simulator draws a frame every few seconds, so a 3 s line can come and go inside one drawn frame)
        let hold = DevArgs.enabled && UserDefaults.standard.integer(forKey: "StreakHold") != 0
        guard center.current?.identifier != streakIdentifier, !center.queue.contains(where: { $0.identifier == streakIdentifier }) else { return false }
        center.post(streakText(day: day, coins: coins), icon: "flame.fill", identifier: streakIdentifier, sticky: hold, life: streakLineSeconds, onShown: onShown)
        return true
    }

    func tickStreak(dt: Float) {
        guard !isPreview, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        // The streak's waits are REAL seconds (the wall clock), not simulation steps: the room's step is a fixed 1/60 s per drawn frame, so counting `dt` makes "one second" take as long as the
        // frames do (a slow simulator, a thermal / Low Power frame cap, a busy device). The gap since the last check is capped so a long pause (app in the background) never counts as time at home.
        let now = CACurrentMediaTime()
        if Self.streakWall == 0 { Self.streakWall = now }
        guard now - Self.streakWall >= 1.0 else { return }
        let elapsed = min(now - Self.streakWall, 5.0)
        Self.streakWall = now
        let book = TipBook.shared
        let d = UserDefaults.standard
        if DevArgs.enabled, d.integer(forKey: "StreakOff") != 0 { return }
        let ready = !tripActive && !focus.isActive && !greeting && !roomCovered && !book.coverUp() && !FirstDayTour.shared.holdsGame && !Self.introHold
            && newcomer == nil && newcomerWelcome == nil && !Self.newcomerPending
        guard ready else { return }
        Self.streakHomeSeconds += elapsed          // (real seconds at home, ready, this launch)
        let center = GameMessageCenter.shared
        guard center.current?.identifier != Self.streakIdentifier, !center.queue.contains(where: { $0.identifier == Self.streakIdentifier }) else { return }
        if DevArgs.enabled, !Self.streakSeeded, d.integer(forKey: "StreakDay") > 0 { Self.streakSeeded = true; StreakBook.seed(day: d.integer(forKey: "StreakDay")) }          // capture aid: `-StreakDay N` makes today day N
        guard StreakBook.mayOffer(hasRecord: StreakBook.read(d) != nil, totalPlaySeconds: max(PlayTime.shared.streakSeconds(), DevArgs.enabled ? TimeInterval(d.integer(forKey: "StreakPlaySeconds")) : 0), homeSecondsThisLaunch: Self.streakHomeSeconds) else { return }          // the first streak waits for 10 minutes of play; later days for 1 minute at home
        guard let next = StreakBook.peek() else { return }
        Self.postStreakMessage(day: next.claim.day, coins: next.claim.coins) { [weak self] in
            guard let c = StreakBook.claim(ready: true) else { return }
            self?.bath.wallet.add(c.coins)          // the one earn path: the coin sound and a jump for joy
            Haptic.notify(.success)
        }
    }
    nonisolated(unsafe) static var streakWall: TimeInterval = 0          // (wall time of the last check)
    nonisolated(unsafe) static var streakSeeded = false
    nonisolated(unsafe) static var streakHomeSeconds: TimeInterval = 0
}
