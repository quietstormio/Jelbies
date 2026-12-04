//
//  StoreBook+Packs.swift
//  Premium packs (Store/Packs.swift) and the wardrobe: a piece worn from a pack that is no longer entitled (refund, revoke, Ask to Buy declined later) is taken off, everywhere the
//  look's name is saved (worn, the Show's saved everyday outfit, each Jelmiko's last Show outfit). Runs only after StoreKit has been asked (`PackAccess.refreshed`), never from
//  the last-known cache, so a slow start can never undress anyone.
//

import Foundation

extension StoreBook {
    func watchPackAccess() {
        packObserver = NotificationCenter.default.addObserver(forName: .packAccessChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconcilePackWear() }
        }
        reconcilePackWear()
    }

    /// Takes off every worn pack piece the player no longer owns. True when something changed.
    @discardableResult
    func reconcilePackWear() -> Bool {
        guard PackAccess.refreshed else { revisionTick(); return false }
        var changed = false
        func revoked(_ raw: String) -> Bool { WearLook(rawValue: raw).map { Packs.isPackLook($0) && !PackAccess.grants($0) } ?? false }
        func scrub(_ d: inout [String: [String: String]]) {
            for (k, o) in d { let kept = o.filter { !revoked($0.value) }; if kept.count != o.count { d[k] = kept; changed = true } }
        }
        for (k, o) in saved.worn {
            for (slot, raw) in o where revoked(raw) { saved.wornAt?["\(k)|\(slot)"] = nil }
        }
        scrub(&saved.worn)
        if var h = saved.showHome { scrub(&h); saved.showHome = h }
        if var l = saved.lastShow { scrub(&l); saved.lastShow = l }
        if changed { save() } else { revisionTick() }
        return changed
    }

    /// Wakes views that read pack ownership (the entitlement changed but nothing saved).
    private func revisionTick() { revision += 1 }
}
