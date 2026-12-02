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
    static let shared = SpringStore()

    enum Availability: Equatable { case loading, available, unavailable }
    enum Outcome: Equatable { case success, pending, cancelled, failed, alreadyOwned, unavailable }

    var availability: Availability = .loading
    var products: [String: Product] = [:]
    /// Species ids unlocked by a verified, un-refunded entitlement (a species product or the bundle).
    private(set) var owned: Set<Int> = []
    /// Product ids whose purchase is waiting (Ask to Buy) for a grown-up's approval.
    var pendingIDs: Set<String> = []
    /// Product ids being bought right now (the sheet is up).
    private(set) var busyIDs: Set<String> = []
    /// One short line for the Spring to show after a failed buy / restore (nil = nothing to say).
    var notice: String?

    typealias Purchaser = (Product) async throws -> Product.PurchaseResult
    /// How a purchase is made; tests swap it for a closure that returns `.userCancelled` / `.pending`.
    var purchaser: Purchaser = { try await $0.purchase() }

    static let cacheKey = "SpringStore.owned.v1", pendingKey = "SpringStore.pending.v1"
    private let defaults: UserDefaults
    private var listener: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        owned = SpringProducts.ownedFromCache(defaults.stringArray(forKey: Self.cacheKey) ?? [])
        pendingIDs = Set(defaults.stringArray(forKey: Self.pendingKey) ?? [])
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
        do {
            let found = try await Product.products(for: SpringProducts.allIDs)
            products = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
            availability = products.isEmpty ? .unavailable : .available
        } catch {
            products = [:]; availability = .unavailable
        }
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
        defaults.set(ids.sorted(), forKey: Self.cacheKey)
        let waiting = pendingIDs.subtracting(ids)
        if waiting != pendingIDs { pendingIDs = waiting; defaults.set(waiting.sorted(), forKey: Self.pendingKey) }
    }

    private func handle(_ update: VerificationResult<Transaction>) async {
        guard case .verified(let t) = update else { return }          // an unverified transaction never unlocks anything
        await t.finish()
        if pendingIDs.contains(t.productID) { pendingIDs.remove(t.productID); defaults.set(pendingIDs.sorted(), forKey: Self.pendingKey) }
        await refreshEntitlements()
    }

    // MARK: derived

    func owns(_ species: Int) -> Bool { owned.contains(species) }
    var ownsAll: Bool { Set(SpeciesInfo.special).isSubset(of: owned) }
    var ownedCount: Int { owned.intersection(SpeciesInfo.special).count }
    /// The shop price text, always the App Store's own (`Product.displayPrice`); nil = no such product (the Spring then shows coins only).
    func price(for species: Int) -> String? { SpringProducts.productID(for: species).flatMap { products[$0]?.displayPrice } }
    var bundlePrice: String? { products[SpringProducts.bundleID]?.displayPrice }
    func isPending(_ species: Int) -> Bool { SpringProducts.productID(for: species).map { pendingIDs.contains($0) } ?? false }
    var isBundlePending: Bool { pendingIDs.contains(SpringProducts.bundleID) }
    func isBusy(_ id: String?) -> Bool { id.map { busyIDs.contains($0) } ?? false }
    /// Nothing is for sale (products did not load): the Spring looks exactly as it did before money.
    var moneyAvailable: Bool { availability == .available }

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
        guard let product = products[id] else { return .unavailable }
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
                pendingIDs.insert(id); defaults.set(pendingIDs.sorted(), forKey: Self.pendingKey)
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
