//
//  PremiumCardStateTests.swift
//  The premium store's cash Jelly Spring card and its gold bars: "Loading" while the products load, the price line once they have, and "Not available right now" only after a product request has
//  FINISHED with nothing to sell. Pure functions (PremiumCardState) plus the store's own flags (a second request at once waits for the first).
//

import XCTest
@testable import BobV1

@MainActor
final class PremiumCardStateTests: XCTestCase {
    // MARK: the card

    func testCardPhaseFromPriceAndSettled() {
        XCTAssertEqual(PremiumCardState.phase(hasPrice: false, settled: false), .loading, "nothing yet, nothing finished: loading, never a no")
        XCTAssertEqual(PremiumCardState.phase(hasPrice: false, settled: true), .failed, "a request finished with nothing: the only no")
        XCTAssertEqual(PremiumCardState.phase(hasPrice: true, settled: true), .loaded)
        XCTAssertEqual(PremiumCardState.phase(hasPrice: true, settled: false), .loaded, "a price in hand stays a price while a second request runs")
    }

    func testCardWordsPerPhase() {
        XCTAssertEqual(PremiumCardState.cardText(.loading), "Loading\u{2026}")
        XCTAssertEqual(PremiumCardState.cardText(.loaded), "Costs real money")
        XCTAssertEqual(PremiumCardState.cardText(.failed), "Not available right now")
        XCTAssertEqual(PremiumCardState.cardSpoken(.loading), "loading")
        XCTAssertEqual(PremiumCardState.cardSpoken(.loaded), "Costs real money")
        XCTAssertEqual(PremiumCardState.cardSpoken(.failed), "not available right now")
        for p in [PremiumCardState.Phase.loading, .loaded, .failed] { XCTAssertEqual(PremiumCardState.cardText(p) == "Not available right now", p == .failed) }
    }

    // MARK: the bar

    func testBarWhileLoadingIsNeutralAndDisabled() {
        let b = PremiumCardState.bar(owned: false, pending: false, price: nil, settled: false)
        XCTAssertEqual(b, .loading)
        XCTAssertEqual(PremiumCardState.barText(b, name: "Teddy"), "Loading\u{2026}")
        XCTAssertFalse(PremiumCardState.barEnabled(b)); XCTAssertFalse(PremiumCardState.barShowsCosts(b), "no costs line under a bar with no price")
    }

    func testBarAfterAFailedRequestSaysNotAvailable() {
        let b = PremiumCardState.bar(owned: false, pending: false, price: nil, settled: true)
        XCTAssertEqual(b, .unavailable)
        XCTAssertEqual(PremiumCardState.barText(b, name: "Teddy"), "Not available right now")
        XCTAssertFalse(PremiumCardState.barEnabled(b)); XCTAssertFalse(PremiumCardState.barShowsCosts(b))
    }

    func testBarWithAPriceBuysAndSaysCostsRealMoney() {
        let b = PremiumCardState.bar(owned: false, pending: false, price: "$1.99", settled: true)
        XCTAssertEqual(b, .buy("$1.99"))
        XCTAssertEqual(PremiumCardState.barText(b, name: "Teddy"), "Teddy \u{00B7} $1.99")
        XCTAssertTrue(PremiumCardState.barEnabled(b)); XCTAssertTrue(PremiumCardState.barShowsCosts(b))
        XCTAssertEqual(PremiumCardState.bar(owned: false, pending: false, price: "$1.99", settled: false), .buy("$1.99"), "a price while another request runs is still a price")
    }

    func testBarPendingAndOwned() {
        let p = PremiumCardState.bar(owned: false, pending: true, price: "$1.99", settled: true)
        XCTAssertEqual(p, .pending("$1.99")); XCTAssertFalse(PremiumCardState.barEnabled(p)); XCTAssertTrue(PremiumCardState.barShowsCosts(p))
        XCTAssertEqual(PremiumCardState.barText(p, name: "Teddy"), "Teddy \u{00B7} $1.99")
        for settled in [false, true] {
            let y = PremiumCardState.bar(owned: true, pending: false, price: nil, settled: settled)
            XCTAssertEqual(y, .yours, "owned stays Yours with no network, loading or not")
            XCTAssertEqual(PremiumCardState.barText(y, name: "Teddy"), "Yours"); XCTAssertFalse(PremiumCardState.barEnabled(y)); XCTAssertFalse(PremiumCardState.barShowsCosts(y))
        }
    }

    func testEveryStateOfTheBarHasExactlyOneEnabledCase() {
        let all: [PremiumCardState.Bar] = [.buy("$0.99"), .pending("$0.99"), .yours, .loading, .unavailable]
        XCTAssertEqual(all.filter { PremiumCardState.barEnabled($0) }, [.buy("$0.99")])
        XCTAssertEqual(all.filter { PremiumCardState.barShowsCosts($0) }, [.buy("$0.99"), .pending("$0.99")])
    }

    // MARK: the store's flags

    private func freshStore() -> (SpringStore, String) {
        let name = "premiumcard-\(UUID().uuidString)"
        return (SpringStore(defaults: UserDefaults(suiteName: name)!), name)
    }

    func testAStoreThatHasNeverLoadedIsLoadingNotUnavailable() {
        let (store, name) = freshStore(); defer { UserDefaults().removePersistentDomain(forName: name) }
        XCTAssertFalse(store.packsLoaded); XCTAssertFalse(store.loadingProducts); XCTAssertFalse(store.productsSettled)
        XCTAssertEqual(store.cardPhase, .loading, "before the first request has finished the card never says a no")
        XCTAssertEqual(PremiumCardState.bar(owned: false, pending: false, price: store.price(for: JellyRoster.teddyID), settled: store.productsSettled), .loading)
    }

#if targetEnvironment(simulator)
    /// `-SpringNoProducts 1` (the simulator seam): the request finishes with nothing, so the card and every bar say "Not available right now"; two requests at once both finish and leave the flags clean.
    func testAFinishedRequestWithNoProductsIsTheOnlyNo() async {
        let (store, name) = freshStore(); defer { UserDefaults().removePersistentDomain(forName: name) }
        UserDefaults.standard.set(true, forKey: "SpringNoProducts"); defer { UserDefaults.standard.removeObject(forKey: "SpringNoProducts") }
        async let a: Void = store.loadProducts()
        async let b: Void = store.loadProducts()
        _ = await (a, b)
        XCTAssertTrue(store.packsLoaded); XCTAssertFalse(store.loadingProducts); XCTAssertTrue(store.productsSettled)
        XCTAssertEqual(store.cardPhase, .failed)
        for sp in SpringLineup.onSale { XCTAssertEqual(PremiumCardState.bar(owned: false, pending: false, price: store.price(for: sp), settled: store.productsSettled), .unavailable, "species \(sp)") }
        await store.loadProducts()          // (a retry after a finished request runs again and settles again)
        XCTAssertTrue(store.productsSettled); XCTAssertEqual(store.cardPhase, .failed)
    }
#endif
}
