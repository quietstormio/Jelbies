//
//  SpringStore.swift
//  StoreKit 2 for the Jelly Spring: loads the nine non-consumables, derives what the player owns from `Transaction.currentEntitlements` (StoreKit is the truth; a
//  small UserDefaults copy only fills the first moments after launch and is replaced by every refresh), listens to `Transaction.updates` for the whole run, finishes
//  transactions, and buys / restores. No ads, no coin packs, no loot boxes: the only things sold are the eight launch specials and a bundle of all eight.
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

    static let cacheKey = "SpringStore.owned.v1"
    private let defaults: UserDefaults
    private var listener: Task<Void, Never>?


    init(defaults: UserDefaults = .standard, seedsPackAccess: Bool = false) {
        self.defaults = defaults
        let cached = defaults.stringArray(forKey: Self.cacheKey) ?? []
        owned = SpringProducts.ownedFromCache(cached)
        ownedPackIDs = Set(cached).intersection(Packs.allProductIDs)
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

    func loadProducts() async {
        #if targetEnvironment(simulator)
        // Test seam (simulator only): `-SpringNoProducts 1` behaves as if the App Store returned nothing, even when the scheme loads JellySpring.storekit.
        if UserDefaults.standard.bool(forKey: "SpringNoProducts") { products = [:]; packProducts = [:]; availability = .unavailable; packsLoaded = true; return }
        #endif
        do {
            let found = try await Product.products(for: SpringProducts.allIDs + Packs.allProductIDs)
            let specials = Set(SpringProducts.allIDs)
            products = Dictionary(uniqueKeysWithValues: found.filter { specials.contains($0.id) }.map { ($0.id, $0) })
            packProducts = Dictionary(uniqueKeysWithValues: found.filter { !specials.contains($0.id) }.map { ($0.id, $0) })
            availability = products.isEmpty ? .unavailable : .available
        } catch {
            products = [:]; packProducts = [:]; availability = .unavailable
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
        defaults.set(ids.sorted(), forKey: Self.cacheKey)
        PackAccess.set(ownedPackIDs, fromStoreKit: true)          // (a refund / revoke leaves `ids`: the pieces and tricks go with it, worn ones come off)
        pendingIDs.subtract(ids)
    }

    private func handle(_ update: VerificationResult<Transaction>) async {
        guard case .verified(let t) = update else { return }          // an unverified transaction never unlocks anything
        await t.finish()
        pendingIDs.remove(t.productID)
        await refreshEntitlements()
    }

    // MARK: derived

    func owns(_ species: Int) -> Bool { owned.contains(species) || previewOwned.contains(species) }
    var ownsAll: Bool { Set(SpringProducts.bundleSpecies).isSubset(of: owned.union(previewOwned)) }
    var ownedCount: Int { owned.union(previewOwned).intersection(SpringProducts.bundleSpecies).count }
    /// The shop price text, always the App Store's own (`Product.displayPrice`); nil = no such product (the Spring then shows coins only).
    func price(for species: Int) -> String? {
        if let p = SpringProducts.productID(for: species).flatMap({ products[$0]?.displayPrice }) { return p }
        return previewOn && SpringProducts.slugs[species] != nil ? Self.previewTierPrice(species) : nil          // REMOVE BEFORE APP STORE (layout preview)
    }
    var bundlePrice: String? { products[SpringProducts.bundleID]?.displayPrice ?? (previewOn ? "$9.99" : nil) }
    func isPending(_ species: Int) -> Bool { SpringProducts.productID(for: species).map { pendingIDs.contains($0) } ?? false }
    var isBundlePending: Bool { pendingIDs.contains(SpringProducts.bundleID) }
    func isBusy(_ id: String?) -> Bool { id.map { busyIDs.contains($0) } ?? false }
    /// Nothing is for sale (products did not load): the Spring looks exactly as it did before money.
    var moneyAvailable: Bool { availability == .available || previewOn }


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
        if previewOn, products[id] == nil, packProducts[id] == nil, let req = previewItem(for: id) { return await previewPurchase(id, req) }          // REMOVE BEFORE APP STORE
        guard let product = products[id] ?? packProducts[id] else { return .unavailable }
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

    // MARK: REMOVE BEFORE APP STORE: layout preview (only with the phone test unlock AND no products loaded)
    // The owner walks the whole buying flow on a phone where the App Store has no products: the price shows as the tier's text, a tap runs the real game-side steps
    // (parent gate, busy state), a stand-in card takes the place of Apple's payment sheet, and "Pretend it's paid" owns the item for this run only (memory; never the cache or StoreKit).
    struct PreviewRequest: Equatable { let name: String; let price: String }
    /// True only while the test unlock is on and the App Store gave us nothing. With products loaded, or the unlock off, none of the preview exists.
    var previewOn: Bool { TestAllSpecies.enabled && products.isEmpty }
    private(set) var previewOwned: Set<Int> = []
    /// The stand-in card on screen (nil = none).
    var previewRequest: PreviewRequest?
    @ObservationIgnored private var previewContinuation: CheckedContinuation<Bool, Never>?
    static func previewTierPrice(_ species: Int) -> String {
        SpringLineup.cash(for: species)          // (the category's price: Classics $0.99 ... Shinies $4.99)
    }
    private func previewItem(for id: String) -> PreviewRequest? {
        if id == SpringProducts.bundleID { return PreviewRequest(name: "All 8 specials", price: "$9.99") }
        guard let sp = SpringProducts.species(forProductID: id) else { return nil }
        return PreviewRequest(name: SpeciesInfo.of(sp).name, price: Self.previewTierPrice(sp))
    }
    private func previewPurchase(_ id: String, _ req: PreviewRequest) async -> Outcome {
        guard !busyIDs.contains(id) else { return .pending }
        busyIDs.insert(id); defer { busyIDs.remove(id) }
        notice = nil
        previewRequest = req
        let paid = await withCheckedContinuation { previewContinuation = $0 }
        previewRequest = nil
        guard paid else { return .cancelled }
        if id == SpringProducts.bundleID { previewOwned.formUnion(SpringProducts.bundleSpecies) }
        else if let sp = SpringProducts.species(forProductID: id) { previewOwned.insert(sp) }
        return .success
    }
    func answerPreview(paid: Bool) { previewContinuation?.resume(returning: paid); previewContinuation = nil }
}
