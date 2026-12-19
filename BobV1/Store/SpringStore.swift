//
//  SpringStore.swift
//  StoreKit 2 for the Jelly Spring: loads every non-consumable product (the species specials and the six premium packs; the retired bundle is not asked for), derives what the player owns from `Transaction.currentEntitlements` (StoreKit is the truth; a
//  small UserDefaults copy only fills the first moments after launch and is replaced by every refresh), listens to `Transaction.updates` for the whole run, finishes
//  transactions, and buys / restores. No ads, no coin packs, no loot boxes: the things sold are the single specials and the six premium packs (the old bundle of eight is retired: not sold, only honoured).
//

import Foundation
import StoreKit
import Observation

@MainActor @Observable
final class SpringStore {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let shared = SpringStore(seedsPackAccess: true, delivers: true)

    enum Availability: Equatable { case loading, available, unavailable }
    /// `noRoom`: home and Jelmiko Camp are both full, so nothing was started and nothing was charged (`notice` says to make room).
    enum Outcome: Equatable { case success, pending, cancelled, failed, alreadyOwned, unavailable, noRoom }

    var availability: Availability = .loading
    var products: [String: Product] = [:]
    /// The premium packs' products (Store/Packs.swift), kept apart from the specials. A pack with no entry here is "Not Available Right Now": no price, no buy button.
    var packProducts: [String: Product] = [:]
    /// Product ids of the packs the player owns by a verified, un-refunded entitlement.
    private(set) var ownedPackIDs: Set<String> = []
    /// False until the first product request has finished (the store screen shows a loading state, never a price).
    private(set) var packsLoaded = false
    /// The Full Game product (`FullGame.productID`), kept apart from the specials and the packs. nil = not loaded / not available.
    var fullGameProduct: Product?
    /// True when the Full Game is owned (a verified, un-refunded entitlement), or granted by a dev argument / a test. Views read THIS so they redraw after a purchase.
    private(set) var hasFullGame = false
    /// True while a product request is in flight (launch, the store opening, the cash Spring opening). A screen with no price yet shows its loading state for as long as this is true, never "Not Available Right Now".
    private(set) var loadingProducts = false
    private var loadTask: Task<Void, Never>?
    /// Species ids unlocked by a verified, un-refunded entitlement (a species product or the bundle).
    private(set) var owned: Set<Int> = []
    /// Product ids whose purchase is waiting (Ask to Buy) for a grown-up's approval. In memory only: a declined request sends no transaction, so a saved flag could never clear.
    var pendingIDs: Set<String> = []
    /// Product ids being bought right now (the sheet is up).
    private(set) var busyIDs: Set<String> = []
    /// One short line for the Spring to show after a failed buy / restore (nil = nothing to say).
    var notice: String?

    typealias Purchaser = (Product) async throws -> Product.PurchaseResult
    /// How a purchase is made; tests swap it for a closure that returns `.userCancelled` / `.pending`.
    var purchaser: Purchaser = { try await $0.purchase() }
    /// How the products are asked for; tests swap it for one that throws (a failed reload).
    var productFetcher: ([String]) async throws -> [Product] = { try await Product.products(for: $0) }

    /// Where the Jelmiko the player JUST bought went, for the page they bought it on (set from the purchase's own result, so it shows at once). `serial` changes with every purchase.
    struct Confirmation: Equatable { let serial: Int; let title: String; let detail: String? }
    private(set) var confirmation: Confirmation?
    private var confirmationSerial = 0
    func clearConfirmation() { confirmation = nil }

    /// Whether a bought Jelmiko would have a place (home, else Camp) right now, read live from the save. Tests swap it; the default reads this store's own defaults.
    var roomCheck: () -> Bool = { true }
    /// The shared store places what is bought / restored into the real save and tells the player (StartFlow.announceDelivered); a test store places into its own defaults and tells nobody unless a test sets this.
    var onDelivered: ([StartFlow.Placement], _ userInitiated: Bool) -> Void = { _, _ in }
    /// True once StoreKit itself has answered (a verified refresh): nothing is ever placed from the launch cache.
    private(set) var verified = false
    /// Only the shared store (and a test that asks) places Jelmiko into a save.
    let delivers: Bool

    static let cacheKey = "SpringStore.owned.v1"
    private let defaults: UserDefaults
    private var listener: Task<Void, Never>?


    init(defaults: UserDefaults = .standard, seedsPackAccess: Bool = false, delivers: Bool = false) {
        self.defaults = defaults
        self.delivers = delivers
        roomCheck = { let l = JellyCamp.savedLists(defaults); return JellyCamp.destination(home: l.home.count, camp: l.camp.count) != .full }
        if delivers { onDelivered = { StartFlow.shared.announceDelivered($0, rebuild: $1, defaults: defaults) } }
        let cached = defaults.stringArray(forKey: Self.cacheKey) ?? []
        owned = SpringProducts.ownedFromCache(cached)
        ownedPackIDs = Set(cached).intersection(Packs.allProductIDs)
        if seedsPackAccess { FullGame.entitled = cached.contains(FullGame.productID) }          // (the last-known answer fills the first moments, like the packs)
        hasFullGame = FullGame.unlocked
        if seedsPackAccess { PackAccess.set(ownedPackIDs, fromStoreKit: false) }          // (the last-known packs fill the first moments; nothing is taken away until StoreKit has answered)
    }


    // MARK: launch

    /// App launch: the updates listener first (so nothing that arrives while loading is missed), then the entitlements, then the products. Safe to call twice.
    func start() {
        guard listener == nil else { return }
        listener = Task { [weak self] in
            for await update in Transaction.updates {
                guard let self else { return }
                await self.handle(update)
            }
        }
        Task { await refreshEntitlements(); await loadProducts() }          // (a Jelmiko bought earlier is placed when the room next builds, or on Restore: StartFlow.enterGame)
    }

    /// Stops the listener (tests only: a store per test).
    func stop() { listener?.cancel(); listener = nil }

    /// True once a request has finished and none is running now: only then may a screen say a product is "Not Available Right Now".
    var productsSettled: Bool { packsLoaded && !loadingProducts }

    /// Asks the App Store for every product. Safe to call twice at once (launch, the store opening and the cash Spring opening can overlap): a second caller waits for the request in flight, so a late failure never wipes an earlier success.
    func loadProducts() async {
        if let running = loadTask { await running.value; return }
        loadingProducts = true
        let task = Task { await fetchProducts() }          // (a Task of its own: a page that closes while it runs does not cancel the App Store request)
        loadTask = task
        await task.value
        loadTask = nil; loadingProducts = false
    }

    private func fetchProducts() async {
        #if targetEnvironment(simulator)
        // Test seam (simulator only): `-SpringNoProducts 1` behaves as if the App Store returned nothing, even when the scheme loads JellySpring.storekit.
        if UserDefaults.standard.bool(forKey: "SpringNoProducts") { products = [:]; packProducts = [:]; availability = .unavailable; packsLoaded = true; return }
        #endif
        do {
            let found = try await productFetcher(SpringProducts.allIDs + Packs.allProductIDs + [FullGame.productID])
            let specials = Set(SpringProducts.allIDs)
            products = Dictionary(uniqueKeysWithValues: found.filter { specials.contains($0.id) }.map { ($0.id, $0) })
            packProducts = Dictionary(uniqueKeysWithValues: found.filter { !specials.contains($0.id) && $0.id != FullGame.productID }.map { ($0.id, $0) })
            fullGameProduct = found.first { $0.id == FullGame.productID }
            availability = products.isEmpty ? .unavailable : .available
        } catch {
            // a failed reload keeps the prices that had already loaded; only a store that has never loaded anything is unavailable
            if products.isEmpty && packProducts.isEmpty { availability = .unavailable }
        }
        packsLoaded = true
    }

    // MARK: entitlements

    /// Re-derives ownership from StoreKit: every verified, un-revoked non-consumable in `currentEntitlements`. A refund / revocation drops out here (creatures already adopted stay).
    func refreshEntitlements() async {
        var ids = Set<String>()
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil else { continue }
            ids.insert(t.productID)
        }
        apply(entitled: ids)
        verified = true
    }

    // MARK: delivery (a bought or restored Jelmiko becomes ONE Jelmiko: home if there is room, else Jelmiko Camp)

    /// Places every owned Jelmiko that has not been placed yet (the ledger, SpringDelivery.swift), in the stable order: home while it has fewer than 3, then Camp; stops when both are full
    /// (the rest stay owned, free to adopt at the Spring, and are placed at the next chance). Nothing awaits between the check, the placing and the ledger write, so two callers can never place one twice.
    /// Only after StoreKit has answered, only for a player with a save and the Full Game. `userInitiated` = the player just bought / restored (the room may be rebuilt for one arriving home right now).
    @discardableResult
    func deliverOwned(userInitiated: Bool = false, tellsCamp: Bool = true) -> [StartFlow.Placement] {
        guard delivers, verified, FullGame.unlocked, StartFlow.hasSave(defaults) else { return [] }
        let l = JellyCamp.savedLists(defaults)
        SpringDelivery.bootstrap(owned: owned, home: l.home, camp: l.camp, defaults)
        var placed: [StartFlow.Placement] = []
        for sp in SpringDelivery.pending(owned: owned, delivered: SpringDelivery.ledger(defaults)) {
            let now = JellyCamp.savedLists(defaults)
            let mine = JellyCamp.owned(home: now.home, camp: now.camp)
            let traits = JellyCandidates.make(species: sp, dayKey: JellyVariantBook.dayKey(), classic: true, owned: mine.filter { JellyRoster.species($0) == sp }.count).first?.traits
            let name = JellyRoster.suggestedName(species: sp, taken: mine.map(JellyRoster.nameOf))
            guard let p = StartFlow.placeNew(species: sp, name: name, variant: nil, traits: traits, first: false, defaults) else { break }          // both full: nothing is lost, the entitlement stays
            SpringDelivery.record(sp, defaults)
            placed.append(p)
        }
        if !placed.isEmpty {
            // (a buy tells the player on its own page at once, so the late room banner for Camp is left out; the arrival at home is the same)
            onDelivered(tellsCamp ? placed : placed.filter { $0.destination == .home }, userInitiated)
            if !tellsCamp, delivers, let c = placed.last(where: { $0.destination == .camp }) { StartFlow.shared.campArrival = c.id }
        }
        return placed
    }

    private func apply(entitled ids: Set<String>) {
        owned = SpringProducts.ownedSpecies(entitled: ids)
        ownedPackIDs = ids.intersection(Packs.allProductIDs)
        FullGame.entitled = ids.contains(FullGame.productID)
        hasFullGame = FullGame.unlocked
        defaults.set(ids.sorted(), forKey: Self.cacheKey)
        PackAccess.set(ownedPackIDs, fromStoreKit: true)          // (a refund / revoke leaves `ids`: the pieces go with it, worn ones come off)
        pendingIDs.subtract(ids)
    }

    private func handle(_ update: VerificationResult<Transaction>) async {
        guard case .verified(let t) = update else { return }          // an unverified transaction never unlocks anything
        await t.finish()
        pendingIDs.remove(t.productID)
        await refreshEntitlements()
    }

    // MARK: derived

    func owns(_ species: Int) -> Bool { owned.contains(species) }
    /// The shop price text, always the App Store's own (`Product.displayPrice`); nil = no such product (the Spring then shows coins only).
    func price(for species: Int) -> String? {
        SpringProducts.productID(for: species).flatMap { products[$0]?.displayPrice }
    }
    func isPending(_ species: Int) -> Bool { SpringProducts.productID(for: species).map { pendingIDs.contains($0) } ?? false }
    func isBusy(_ id: String?) -> Bool { id.map { busyIDs.contains($0) } ?? false }
    /// Nothing is for sale (products did not load): the Spring looks exactly as it did before money.
    var moneyAvailable: Bool { availability == .available }
    /// The cash Jelly Spring card's state: loaded once any on-sale Jelmiko has a price (the same prices its bars show), failed only after a request has finished with none.
    var cardPhase: PremiumCardState.Phase { PremiumCardState.phase(hasPrice: SpringLineup.onSale.contains { price(for: $0) != nil }, settled: productsSettled) }


    // MARK: the Full Game

    /// The App Store's own price text for the Full Game; nil = not loaded (never a made-up price).
    var fullGamePrice: String? { fullGameProduct?.displayPrice }
    var isFullGamePending: Bool { pendingIDs.contains(FullGame.productID) }
    var isFullGameBusy: Bool { busyIDs.contains(FullGame.productID) }
    /// Re-reads the process-wide flag (a dev grant or a test changed it) so views redraw.
    func syncFullGame() { hasFullGame = FullGame.unlocked }
    /// Buys the Full Game. Never charges once owned.
    @discardableResult
    func buyFullGame() async -> Outcome {
        if hasFullGame { return .alreadyOwned }
        return await purchase(FullGame.productID)
    }

    // MARK: premium packs

    func owns(pack: Pack) -> Bool { ownedPackIDs.contains(pack.productID) }
    /// The App Store's own price text for the pack (`Product.displayPrice`); nil = the pack cannot be bought now (never a made-up price).
    func price(for pack: Pack) -> String? { packProducts[pack.productID]?.displayPrice }
    func isPending(pack: Pack) -> Bool { pendingIDs.contains(pack.productID) }
    func isBusy(pack: Pack) -> Bool { busyIDs.contains(pack.productID) }
    /// Buys one pack. Never charges for one already owned.
    @discardableResult
    func buy(pack: Pack) async -> Outcome {
        guard FullGame.unlocked else { return .unavailable }          // (premium packs are for Full Game owners only)
        if owns(pack: pack) { return .alreadyOwned }
        return await purchase(pack.productID)
    }

    // MARK: buy / restore


    /// Buys the product of one special. Never charges for one already owned.
    @discardableResult
    func buy(species: Int) async -> Outcome {
        guard FullGame.unlocked else { return .unavailable }          // (the $ Jelmiko are premium: Full Game owners only)
        if owns(species) { return .alreadyOwned }
        guard let id = SpringProducts.productID(for: species) else { return .unavailable }
        guard roomCheck() else { notice = SpringDelivery.noRoomText; return .noRoom }          // home AND Camp full: no payment sheet, nothing charged
        return await purchase(id)
    }

    private func purchase(_ id: String) async -> Outcome {
        guard let product = products[id] ?? packProducts[id] ?? (id == FullGame.productID ? fullGameProduct : nil) else { return .unavailable }
        guard !busyIDs.contains(id), !pendingIDs.contains(id) else { return .pending }
        busyIDs.insert(id); defer { busyIDs.remove(id) }
        notice = nil; confirmation = nil
        do {
            switch try await purchaser(product) {
            case .success(let verification):
                guard case .verified(let t) = verification else { notice = "That purchase could not be verified."; return .failed }
                await t.finish()
                await refreshEntitlements()
                let placed = deliverOwned(userInitiated: true, tellsCamp: false)
                if let p = placed.last, let c = SpringStates.purchaseConfirmation(name: JellyRoster.nameOf(p.id), destination: p.destination) {
                    confirmationSerial += 1
                    confirmation = Confirmation(serial: confirmationSerial, title: c.title, detail: c.detail)
                }
                return .success
            case .pending:
                pendingIDs.insert(id)
                return .pending
            case .userCancelled:
                return .cancelled
            @unknown default:
                return .failed
            }
        } catch {
            notice = "The App Store could not finish that. Please try again."
            return .failed
        }
    }

    /// "Restore Purchases": asks the App Store to sync, then re-derives. True = the sync itself worked.
    @discardableResult
    func restore() async -> Bool {
        notice = nil
        var ok = true
        do { try await AppStore.sync() } catch { ok = false; notice = "Could not reach the App Store. Please try again." }
        await refreshEntitlements()
        deliverOwned(userInitiated: true)
        return ok
    }
}
