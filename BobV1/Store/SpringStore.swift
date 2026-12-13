//
//  SpringStore.swift
//  StoreKit 2 for the Jelly Spring: loads every non-consumable product (the species specials, the bundle and the six premium packs: 36 ids, of which 25 are on sale in 1.0), derives what the player owns from `Transaction.currentEntitlements` (StoreKit is the truth; a
//  small UserDefaults copy only fills the first moments after launch and is replaced by every refresh), listens to `Transaction.updates` for the whole run, finishes
//  transactions, and buys / restores. No ads, no coin packs, no loot boxes: the things sold are the single specials, a bundle of the eight launch specials, and the six premium packs.
//

import Foundation
import StoreKit
import Observation

@MainActor @Observable
final class SpringStore {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let shared = SpringStore(seedsPackAccess: true)

    enum Availability: Equatable { case loading, available, unavailable }
    enum Outcome: Equatable { case success, pending, cancelled, failed, alreadyOwned, unavailable }

    var availability: Availability = .loading
    var products: [String: Product] = [:]
    /// The premium packs' products (Store/Packs.swift), kept apart from the specials. A pack with no entry here is "Not available right now": no price, no buy button.
    var packProducts: [String: Product] = [:]
    /// Product ids of the packs the player owns by a verified, un-refunded entitlement.
    private(set) var ownedPackIDs: Set<String> = []
    /// False until the first product request has finished (the store screen shows a loading state, never a price).
    private(set) var packsLoaded = false
    /// The Full Game product (`FullGame.productID`), kept apart from the specials and the packs. nil = not loaded / not available.
    var fullGameProduct: Product?
    /// True when the Full Game is owned (a verified, un-refunded entitlement), or granted by a dev argument / a test. Views read THIS so they redraw after a purchase.
    private(set) var hasFullGame = false
    /// True while a product request is in flight (launch, the store opening, the cash Spring opening). A screen with no price yet shows its loading state for as long as this is true, never "Not available right now".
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

    static let cacheKey = "SpringStore.owned.v1"
    private let defaults: UserDefaults
    private var listener: Task<Void, Never>?


    init(defaults: UserDefaults = .standard, seedsPackAccess: Bool = false) {
        self.defaults = defaults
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
        Task { await refreshEntitlements(); await loadProducts() }
    }

    /// Stops the listener (tests only: a store per test).
    func stop() { listener?.cancel(); listener = nil }

    /// True once a request has finished and none is running now: only then may a screen say a product is "Not available right now".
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
    var ownsAll: Bool { Set(SpringProducts.bundleSpecies).isSubset(of: owned) }
    var ownedCount: Int { owned.intersection(SpringProducts.bundleSpecies).count }
    /// The shop price text, always the App Store's own (`Product.displayPrice`); nil = no such product (the Spring then shows coins only).
    func price(for species: Int) -> String? {
        SpringProducts.productID(for: species).flatMap { products[$0]?.displayPrice }
    }
    var bundlePrice: String? { products[SpringProducts.bundleID]?.displayPrice }
    func isPending(_ species: Int) -> Bool { SpringProducts.productID(for: species).map { pendingIDs.contains($0) } ?? false }
    var isBundlePending: Bool { pendingIDs.contains(SpringProducts.bundleID) }
    func isBusy(_ id: String?) -> Bool { id.map { busyIDs.contains($0) } ?? false }
    /// Nothing is for sale (products did not load): the Spring looks exactly as it did before money.
    var moneyAvailable: Bool { availability == .available }
    /// The cash Jelly Spring card's state: loaded once any on-sale Jelmiko has a price (the same prices its bars show), failed only after a request has finished with none.
    var cardPhase: PremiumCardState.Phase { PremiumCardState.phase(hasPrice: SpringLineup.onSale.contains { price(for: $0) != nil }, settled: productsSettled) }


    // MARK: the Full Game

    /// The App Store's own price text for the Full Game; nil = not loaded (never a made-up price).
    var fullGamePrice: String? { fullGameProduct?.displayPrice }
    /// TRIAL ONLY: the products have settled and the Full Game is not among them (so the button grants it locally instead of saying "Not available").
    var trialLocalUnlock: Bool { fullGameProduct == nil && productsSettled && !hasFullGame }
    var isFullGamePending: Bool { pendingIDs.contains(FullGame.productID) }
    var isFullGameBusy: Bool { busyIDs.contains(FullGame.productID) }
    /// Re-reads the process-wide flag (a dev grant or a test changed it) so views redraw.
    func syncFullGame() { hasFullGame = FullGame.unlocked }
    /// Buys the Full Game. Never charges once owned.
    @discardableResult
    func buyFullGame() async -> Outcome {
        if hasFullGame { return .alreadyOwned }
        if trialLocalUnlock { Trial20.grantFullGame(defaults); syncFullGame(); return .success }          // TRIAL ONLY: remove before release (no product in App Store Connect yet: grant locally, no charge)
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
        if owns(pack: pack) { return .alreadyOwned }
        return await purchase(pack.productID)
    }

    // MARK: buy / restore


    /// Buys the product of one special. Never charges for one already owned.
    @discardableResult
    func buy(species: Int) async -> Outcome {
        if owns(species) { return .alreadyOwned }
        guard let id = SpringProducts.productID(for: species) else { return .unavailable }
        return await purchase(id)
    }
    /// Buys the bundle (all eight). Never charges once every special is owned.
    @discardableResult
    func buyBundle() async -> Outcome {
        if ownsAll { return .alreadyOwned }
        return await purchase(SpringProducts.bundleID)
    }

    private func purchase(_ id: String) async -> Outcome {
        guard let product = products[id] ?? packProducts[id] ?? (id == FullGame.productID ? fullGameProduct : nil) else { return .unavailable }
        guard !busyIDs.contains(id), !pendingIDs.contains(id) else { return .pending }
        busyIDs.insert(id); defer { busyIDs.remove(id) }
        notice = nil
        do {
            switch try await purchaser(product) {
            case .success(let verification):
                guard case .verified(let t) = verification else { notice = "That purchase could not be verified."; return .failed }
                await t.finish()
                await refreshEntitlements()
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
        return ok
    }
}
