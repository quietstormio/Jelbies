//
//  SpringDelivery.swift
//  What a real-money Jelmiko becomes once it is bought or restored: ONE Jelmiko, placed by the same rule as every adoption (`JellyCamp.destination`: home while it has fewer than 3, else
//  Jelmiko Camp, else nowhere). Pure rules and the ledger only; SpringStore.deliverOwned does the placing and StartFlow.announceDelivered does the telling.
//
//  The ledger ("SpringStore.delivered.v1" = [species]) holds every species that has been placed once, so a second restore, a refresh or a relaunch never places a second one. A species
//  that could not be placed (home and Camp full) is NOT in the ledger: its entitlement stays, it is placed at the next chance, and it can always be adopted free at the Spring meanwhile.
//  The ledger survives "Start Over" (StartFlow.wipeAll keeps it, like the intro flag): a new game never gets the old purchases dropped into it; they stay free to adopt.
//

import Foundation

nonisolated enum SpringDelivery {
    static let ledgerKey = "SpringStore.delivered.v1"

    static func ledger(_ d: UserDefaults) -> Set<Int> { Set((d.array(forKey: ledgerKey) as? [Int]) ?? []) }
    static func record(_ species: Int, _ d: UserDefaults) { d.set(ledger(d).union([species]).sorted(), forKey: ledgerKey) }

    /// The stable order: the Spring's own page order (`SpringLineup.onSale`), then any other look by id. The first ones go home, the rest to Camp.
    static func order(_ species: Set<Int>) -> [Int] {
        let page = SpringLineup.onSale.filter(species.contains)
        return page + species.subtracting(page).sorted()
    }
    /// What still has to be placed: owned, not in the ledger, in the stable order.
    static func pending(owned: Set<Int>, delivered: Set<Int>) -> [Int] { order(owned.subtracting(delivered)) }

    /// A save that existed before the ledger (two or more Jelmiko, or any at Camp) already adopted what it owns by hand: those species count as placed. A fresh install (the starter alone) does not.
    static func bootstrap(owned: Set<Int>, home: [Int], camp: [Int], _ d: UserDefaults) {
        guard d.object(forKey: ledgerKey) == nil else { return }
        let established = home.count >= 2 || !camp.isEmpty
        let present = Set(JellyCamp.owned(home: home, camp: camp).map { JellyRoster.species($0) })
        d.set(established ? owned.intersection(present).sorted() : [], forKey: ledgerKey)
    }

    /// The one plain sentence for a buy / adoption that has nowhere to go (nothing is charged).
    static let noRoomText = "Home and Camp are full. Say goodbye to one at Camp to make room."
}
