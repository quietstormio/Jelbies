//
//  Packs.swift
//  Premium packs: a few pieces of clothing (and, in some, a few tricks), sold for real money as ONE non-consumable each (`io.mgsllc.BobV1.pack.<slug>`).
//  Ownership is the StoreKit entitlement and nothing else: owning the product grants every item, a refund or revoke takes them all away again, and Restore grants them
//  again. Pack pieces are never put in `StoreBook.saved.wearables` (so there are no per-copy counts, nothing to sell back, and no coins to mint by sell + Restore);
//  any Jelmiko can wear one, each wears one piece per slot. The price is NEVER written here: it comes only from StoreKit's `Product.displayPrice`.
//  PILOT CONTENT: every pack below is "PILOT - owner to confirm" (pieces from wear-pack2-b1, tricks that already exist as coin tricks).
//

import Foundation

nonisolated struct Pack: Identifiable, Sendable, Equatable {
    /// The STABLE key: the product id's last part. Never rename.
    let slug: String
    /// Short, plain, hand-written.
    let title: String
    let line: String
    let clothing: [WearLook]
    let tricks: [VoiceTrick]
    /// Shown on the pack page until the owner signs the contents off.
    var pilot = true

    var id: String { slug }
    var productID: String { Packs.prefix + slug }
    var clothingIDs: [String] { clothing.map(\.rawValue) }
    var trickIDs: [String] { tricks.map(\.rawValue) }
    /// What the try-on starts with: the first piece of each slot (one piece per slot can be on a Jelmiko).
    var defaultTryOn: Set<WearLook> {
        var seen = Set<WearSlot>(), out = Set<WearLook>()
        for l in clothing where seen.insert(l.slot).inserted { out.insert(l) }
        return out
    }
    var itemCount: Int { clothing.count + tricks.count }
}

nonisolated enum Packs {
    static let prefix = "io.mgsllc.BobV1.pack."

    /// The pilot packs, the featured one first. Pieces are pack-2 pilots only.
    static let all: [Pack] = [
        Pack(slug: "capital", title: "Capital Pack", line: "Caps, a beanie, city kicks, a watch and a bracelet for a day in the city.",
             clothing: [.snapbackDc, .mdCap, .vaCap, .watchSport, .beanieStarsBars, .sneakerCity, .braceletLink], tricks: [.moonwalk, .headstand]),
        Pack(slug: "hearts", title: "Heart Pack", line: "Heart shades, hats, sneakers and a charm for your Jelmiko.",
             clothing: [.heartGloss, .heartBoppers, .heartBracelet, .catPastel, .beretHeart, .beanieHeart, .sneakerHeart], tricks: [.bow, .dizzySpin]),
        Pack(slug: "shades", title: "Shades Pack", line: "Shades and specs for every kind of day.",
             clothing: [.aviatorsGold, .retroRound, .shieldShades, .pixelShades, .nerdGlasses, .browlineShades, .ovalSlim, .rimlessSunset], tricks: []),
        Pack(slug: "dapper", title: "Dapper Pack", line: "Classic hats, bow ties and a dress watch for a fancy day out.",
             clothing: [.porkpieCamel, .boaterStraw, .bowlerHat, .capBaker, .fedoraGrey, .tophatSilk, .bowtieSatin, .bowtieDots, .watchDress], tricks: []),
        Pack(slug: "chill", title: "Chill Pack", line: "Beanies, bucket hats, earmuffs, ski goggles and fuzzy boots for cozy days.",
             clothing: [.beanieChunky, .beanieEarflap, .bucketNavy, .bucketCamo, .clogsComfy, .skiGoggles, .bootsFuzzy, .earmuffsFluffy, .headbandKnit, .wristWarmers, .beanieStripeNavy, .beanieStripeIce, .beanieStripeForest, .beanieStripeGold], tricks: []),
        Pack(slug: "showtime", title: "Showtime Pack", line: "A star tiara, gold sneakers, a laurel and headphones for the big stage.",
             clothing: [.laurelGold, .starBangle, .headphonesStudio, .tiaraStar, .shadesStarstud, .sneakerGold], tricks: []),
    ]
    static var featured: Pack { all[0] }
    static var allProductIDs: [String] { all.map(\.productID) }

    /// Looks that must never be in a pack (nothing is excluded today).
    static let excludedLooks: Set<WearLook> = []

    static func pack(slug: String) -> Pack? { all.first { $0.slug == slug } }
    static func pack(productID: String) -> Pack? { all.first { $0.productID == productID } }
    /// Every look sold in any pack (owned or not).
    static let allLooks: Set<WearLook> = Set(all.flatMap(\.clothing))
    static func isPackLook(_ l: WearLook) -> Bool { allLooks.contains(l) }

    /// The packs a set of entitled product ids unlocks.
    static func owned(entitled ids: Set<String>) -> [Pack] { all.filter { ids.contains($0.productID) } }
    static func looks(entitled ids: Set<String>) -> Set<WearLook> { Set(owned(entitled: ids).flatMap(\.clothing)) }
    static func tricks(entitled ids: Set<String>) -> Set<VoiceTrick> { Set(owned(entitled: ids).flatMap(\.tricks)) }
}

extension Notification.Name { static let packAccessChanged = Notification.Name("PackAccessChanged") }

/// What the player's pack entitlements grant RIGHT NOW. SpringStore writes it after every entitlement refresh; StoreBook only reads it.
enum PackAccess {
    private(set) static var entitled: Set<String> = []
    /// True once a refresh from StoreKit has completed this run (before that, only the last-known cache is here, so nothing is ever taken away from it).
    private(set) static var refreshed = false

    static func set(_ ids: Set<String>, fromStoreKit: Bool) {
        entitled = ids.intersection(Packs.allProductIDs)
        if fromStoreKit { refreshed = true }
        NotificationCenter.default.post(name: .packAccessChanged, object: nil)
    }
    static func reset() { entitled = []; refreshed = false }
    static func grants(_ l: WearLook) -> Bool { Packs.looks(entitled: entitled).contains(l) }
    static func grants(_ t: VoiceTrick) -> Bool { Packs.tricks(entitled: entitled).contains(t) }
    static var ownedPacks: [Pack] { Packs.owned(entitled: entitled) }
}
