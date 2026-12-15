//
//  SpringStates.swift
//  What the Jelly Spring and its Town square say and allow, as pure functions of how many creatures are at home and at Jelmiko Camp, the wallet and the price.
//  (AdoptionCenter and TownUI only draw what these return.)
//
//    home has room (< 3)            today's flow: "n/3 at home", "Choose <personality> <coin> price", "Bring <name> home"
//    home full, Camp has room       "3/3 at home · new one goes to Camp", same pick button at the Camp price, "Send <name> to Camp"; the Town square is open
//    home full AND Camp full        "Home and Camp are full": pick button disabled, nothing can be bought, the Town square is dimmed
//    not enough coins               "Need N more JellyCoins" (disabled), whatever the state
//

import Foundation

nonisolated enum SpringStates {
    enum Pick: Equatable {
        case choose                  // nothing picked yet
        case free                    // the free first gift
        case price(Int)              // affordable: "Choose <personality>" + coin + price
        case needMore(Int)           // the coins still missing
        case full                    // home and Camp are both full
    }

    static func homeFull(_ home: Int) -> Bool { home >= JellyRoster.maxCount }
    /// A new one would go to Camp (home is full, Camp has room).
    static func goesToCamp(home: Int, camp: Int) -> Bool { JellyCamp.destination(home: home, camp: camp) == .camp }
    static func bothFull(home: Int, camp: Int) -> Bool { JellyCamp.destination(home: home, camp: camp) == .full }

    /// The status line under the species dots.
    static func roomText(home: Int, camp: Int) -> String {
        let cap = JellyRoster.maxCount, n = min(home, cap)
        switch JellyCamp.destination(home: home, camp: camp) {
        case .home: return "\(n)/\(cap) at home"
        case .camp: return "\(n)/\(cap) at home \u{00B7} new one goes to Camp"
        case .full: return "Home and Camp are full"
        }
    }

    /// The pick page's button state. `price` is `AdoptionPrice.next(home:camp:...)` (nil = nowhere to put it).
    static func pick(first: Bool, hasPick: Bool, home: Int, camp: Int, wallet: Int, price: Int?) -> Pick {
        guard hasPick else { return .choose }
        if first { return .free }
        guard let p = price, !bothFull(home: home, camp: camp) else { return .full }
        return p > wallet ? .needMore(p - wallet) : .price(p)
    }
    static func enabled(_ p: Pick) -> Bool { switch p { case .free, .price: return true; default: return false } }
    /// The words (the affordable one is drawn with a coin and the price instead of text).
    static func pickText(_ p: Pick, title: String? = nil) -> String {
        switch p {
        case .choose: return "Pick one of the three"
        case .free, .price: return "Choose \(title ?? "this one")"
        case .needMore(let n): return "Need \(n) more JellyCoins"
        case .full: return "Home and Camp are full"
        }
    }

    /// The species page's button: the price in the button before any tap, and the one line that matters (nothing at all when there is room at home and nothing is missing).
    struct SpeciesButton: Equatable {
        enum Price: Equatable { case free, yours, coins(Int) }
        var price: Price?          // nil: nowhere to put it
        var note: String?
        var dim: Bool              // the price is out of reach
    }
    /// `coins` = `AdoptionPrice.next` for this page (nil = home and Camp are full); `money` = the App Store price text when it is loaded and not yet owned.
    static func speciesButton(first: Bool, owned: Bool, coins: Int?, wallet: Int, home: Int, camp: Int, money: String?) -> SpeciesButton {
        if first { return SpeciesButton(price: .free, note: nil, dim: false) }
        if bothFull(home: home, camp: camp) || coins == nil { return SpeciesButton(price: nil, note: "Home and Camp are full", dim: false) }
        let toCamp = goesToCamp(home: home, camp: camp) ? "Goes to Camp" : nil
        if owned { return SpeciesButton(price: .yours, note: toCamp, dim: false) }
        let c = coins ?? 0
        var notes: [String] = []
        if c > wallet { notes.append("Need \((c - wallet).formatted(.number.grouping(.automatic))) more") }
        if let toCamp { notes.append(toCamp) }
        if let money { notes.append("or \(money)") }
        return SpeciesButton(price: .coins(c), note: notes.isEmpty ? nil : notes.joined(separator: " \u{00B7} "), dim: c > wallet)
    }

    /// What adopting costs in coins: a special the player owns (bought with money) is free whenever there is room (`coins` is nil when nowhere to put it); the coin prices themselves never change.
    static func adoptPrice(coins: Int?, owned: Bool) -> Int? { owned ? coins.map { _ in 0 } : coins }

    // MARK: money (the real-money choice next to the coin one; Store/SpringStore.swift has the StoreKit side)

    /// The money button on a special's pick page.
    enum Money: Equatable {
        case hidden                  // no money for this page at all (not one of the eight StoreKit specials, or not the More Spring)
        case unavailable             // a StoreKit special whose products did not load (offline / not set up): the button is there, greyed, "Not available"
        case buy(String)             // the App Store's own price text (Product.displayPrice)
        case pending(String)         // Ask to Buy: waiting for a grown-up
        case full(String)            // home and Camp are both full: disabled, says why
        case yours                   // already owned: adopting is free
    }
    static func money(owned: Bool, price: String?, pending: Bool, home: Int, camp: Int) -> Money {
        if owned { return .yours }
        guard let price else { return .hidden }
        if bothFull(home: home, camp: camp) { return .full(price) }
        return pending ? .pending(price) : .buy(price)
    }
    static func moneyEnabled(_ m: Money) -> Bool { if case .buy = m { return true }; return false }

    /// The bundle row ("All 8 specials"): hidden when nothing loaded or everything is owned; says how many of the eight are already owned (StoreKit does not discount them).
    enum Bundle: Equatable {
        case hidden
        case buy(price: String, alreadyOwned: Int)
        case pending(price: String)
        case full(price: String)
    }
    static func bundle(price: String?, ownedCount: Int, total: Int, pending: Bool, home: Int, camp: Int) -> Bundle {
        guard let price, ownedCount < total else { return .hidden }
        if bothFull(home: home, camp: camp) { return .full(price: price) }
        return pending ? .pending(price: price) : .buy(price: price, alreadyOwned: ownedCount)
    }
    /// The small line under the bundle's price.
    static func bundleNote(total: Int, alreadyOwned: Int) -> String {
        alreadyOwned == 0 ? "Every special, for good" : "Includes the \(alreadyOwned) you already own"
    }

    /// The naming page's button.
    static func namingText(name: String, home: Int, camp: Int) -> String {
        goesToCamp(home: home, camp: camp) ? "Send \(name) to Camp" : "Bring \(name) home"
    }
    /// What the Spring's moment says over the creature.
    static func celebrationText(name: String, toCamp: Bool) -> String { toCamp ? "\(name) is off to Jelmiko Camp!" : "\(name) is coming home!" }
    /// The one short line in the room afterwards.
    static func roomNote(name: String) -> String { "\(name) is at Jelmiko Camp" }

    /// The Town square: closed only when home and Camp are both full.
    static func townEnabled(home: Int, camp: Int) -> Bool { !bothFull(home: home, camp: camp) }
    static func townSub(home: Int, camp: Int) -> String {
        let cap = JellyRoster.maxCount
        return bothFull(home: home, camp: camp) ? "Home and Camp are full" : "\(min(home, cap))/\(cap) at home"
    }
}

/// What the premium store's cash Jelly Spring says while its products load, once they have, and when they could not be loaded (pure; PremiumStoreView and SkinPackPage only draw it).
/// "Not available right now" is only ever shown after a request has FINISHED with nothing to sell; until then the neutral "Loading" shows, so a slow connection never reads a no that turns into a yes.
nonisolated enum PremiumCardState {
    /// The store front card's state: `hasPrice` = at least one on-sale Jelmiko has a price; `settled` = a product request has finished and none is running now (`SpringStore.productsSettled`).
    enum Phase: Equatable { case loading, loaded, failed }
    static func phase(hasPrice: Bool, settled: Bool) -> Phase { hasPrice ? .loaded : (settled ? .failed : .loading) }
    /// The card's right-hand line: "Costs real money" only when a bar inside can really charge.
    static func cardText(_ p: Phase) -> String {
        switch p { case .loading: return "Loading\u{2026}"; case .loaded: return "Costs Real Money"; case .failed: return "Not Available Right Now" }
    }
    /// The card's spoken ending.
    static func cardSpoken(_ p: Phase) -> String {
        switch p { case .loading: return "loading"; case .loaded: return "Costs real money"; case .failed: return "not available right now" }
    }

    /// One Jelmiko page's gold bar.
    enum Bar: Equatable { case buy(String), pending(String), yours, loading, unavailable }
    static func bar(owned: Bool, pending: Bool, price: String?, settled: Bool) -> Bar {
        if owned { return .yours }
        if let price { return pending ? .pending(price) : .buy(price) }
        return settled ? .unavailable : .loading
    }
    static func barText(_ b: Bar, name: String) -> String {
        switch b {
        case .buy(let price), .pending(let price): return "\(name) \u{00B7} \(price)"
        case .yours: return "Yours"
        case .loading: return "Loading\u{2026}"
        case .unavailable: return "Not Available Right Now"
        }
    }
    static func barEnabled(_ b: Bar) -> Bool { if case .buy = b { return true }; return false }
    /// "Costs real money" sits under the bar only when a price is on it.
    static func barShowsCosts(_ b: Bar) -> Bool { switch b { case .buy, .pending: return true; default: return false } }
}
