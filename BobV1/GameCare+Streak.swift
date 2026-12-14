//
//  GameCare+Streak.swift
//  The daily streak card (model and numbers: Start/StreakBook.swift). Checked once a second from the room's step. The first open of a day, once the room is up and the welcome gift / home tour
//  are over, queues ONE tip card: "Day N streak!" + "+X JellyCoins" + "Got it". The day is claimed and paid at the moment the card APPEARS (like every tip's flag), through the wallet's own
//  earn path (the coin sound and the jump for joy), so a card that never comes up (a cover, landscape, the app closed) costs the player nothing: the next check offers it again.
//

import Foundation
import UIKit

extension GameCare {
    func tickStreak(dt: Float) {
        streakClock -= dt
        guard streakClock <= 0 else { return }
        streakClock = 1.0
        guard !isPreview, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        let book = TipBook.shared
        if streakPosted { roomCovered ? book.screenClosed("streak") : book.screenOpened("streak") }          // the card belongs to the home room only
        let d = UserDefaults.standard
        if DevArgs.enabled, d.integer(forKey: "StreakOff") != 0 { return }
        let ready = !tripActive && !focus.isActive && !greeting && !roomCovered && !book.coverUp() && !FirstDayTour.shared.holdsGame && !Self.introHold
            && newcomer == nil && newcomerWelcome == nil && !Self.newcomerPending
        guard ready, book.current != "streak", !book.queue.contains("streak") else { return }
        if DevArgs.enabled, !Self.streakSeeded, d.integer(forKey: "StreakDay") > 0 { Self.streakSeeded = true; StreakBook.seed(day: d.integer(forKey: "StreakDay")) }          // capture aid: `-StreakDay N` makes today day N
        guard let next = StreakBook.peek() else { return }
        book.onStreakAppeared = { [weak self] in
            guard let c = StreakBook.claim(ready: true) else { return }
            self?.bath.wallet.add(c.coins)          // the one earn path: the coin sound and a jump for joy
            Haptic.notify(.success)
        }
        book.requestStreak(day: next.claim.day, coins: next.claim.coins)
        streakPosted = true
    }
    nonisolated(unsafe) static var streakSeeded = false
}
