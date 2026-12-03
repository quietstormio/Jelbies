//
//  GameCare+RareNotice.swift
//  "A rare Deep Sea Blue is at the Jelly Spring!": one line on the game's one message bar (GameMessageCenter, like the camp note and the shop toast), no system notification.
//  Only when a rare colour is on offer (RareOffers: a full 24 h from the first sighting), the player can pay the full price and has room at home or Camp, once per offer,
//  and never over a cover, a tip card, a competition or outing, the close-up, or another message.
//

import Foundation

extension GameCare {
    /// Checked twice a second from the room's step.
    func tickRareNotice(dt: Float) {
        rareNoticeClock -= dt
        guard rareNoticeClock <= 0 else { return }
        rareNoticeClock = 1.0
        guard !isPreview, !tripActive, !focus.isActive, !greeting, !roomCovered else { return }          // home only: never over a lobby, the town or Settings
        #if targetEnvironment(simulator)
        if let c = UserDefaults.standard.object(forKey: "CaptureRareNoticeCoins") as? Int {          // capture aid (simulator only): top the wallet up to this many coins, once
            UserDefaults.standard.removeObject(forKey: "CaptureRareNoticeCoins")
            if bath.wallet.count < c { bath.wallet.add(c - bath.wallet.count, silent: true) }
        }
        #endif
        let coins = bath.wallet.count
        _ = Self.rareNoticeCheck(coins: coins, coverUp: TipBook.shared.coverUp(), tipUp: TipBook.shared.current != nil, busyBar: GameMessageCenter.shared.current != nil || !GameMessageCenter.shared.queue.isEmpty)
    }

    /// The decision and the post, with everything outside it passed in (tests). True = the notice was posted (and is marked told).
    @MainActor @discardableResult
    static func rareNoticeCheck(coins: Int, coverUp: Bool, tipUp: Bool, busyBar: Bool, now: Date = Date(), calendar: Calendar = .current, defaults d: UserDefaults = .standard,
                                post: ((String) -> Void)? = nil) -> Bool {
        guard !coverUp, !tipUp, !busyBar else { return false }
        let l = JellyCamp.savedLists(d)
        guard let species = RareOffers.noticeCandidate(coins: coins, home: l.home.count, camp: l.camp.count, now: now, calendar: calendar, d) else { return false }
        RareOffers.markNotified(species: species, now: now, d)
        let text = RareOffers.noticeText(species: species)
        if let post { post(text) } else { GameMessageCenter.shared.post(text, icon: "sparkles", identifier: "rare-spring-notice") }
        return true
    }
}
