//
//  StoreBook.swift
//  What the player owns: counts of food / treats / supplies, unlocked trick pages, wearables and who wears what. Persisted (UserDefaults, JSON, like the
//  roster). Buying spends Drops from the DropsWallet; the starter balance is granted once on first open. Nothing here ever touches money.
//

import Foundation
import Observation

nonisolated enum BuyResult: Equatable, Sendable { case bought, notEnough, alreadyOwned, unknown }

/// Decoding a saved book without ever losing the only copy: when the stored bytes cannot be read, they are first copied to "<key>.corrupt" (kept once, never
/// overwritten by a later failure) so the next save cannot destroy them, and the caller carries on with a fresh book.
nonisolated enum SaveRecovery {
    static func decode<T: Decodable>(_ type: T.Type, key: String, defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do { return try JSONDecoder().decode(type, from: data) }
        catch {
            quarantine(data, key: key, defaults: defaults)
            return nil
        }
    }
    /// Keeps the raw bytes under "<key>.corrupt" unless an earlier unreadable copy is already there.
    static func quarantine(_ data: Data, key: String, defaults: UserDefaults) {
        let k = key + ".corrupt"
        if defaults.data(forKey: k) == nil { defaults.set(data, forKey: k) }
    }
}

extension KeyedDecodingContainer {
    /// A value, or `fallback` when the key is missing or unreadable (an older save, or one field of a newer shape).
    nonisolated func value<T: Decodable>(_ key: Key, _ fallback: T) -> T { (try? decodeIfPresent(T.self, forKey: key)) ?? fallback }
}

@MainActor
@Observable
final class StoreBook {
    struct Saved: Codable {
        var counts: [String: Int] = [:]
        var pages: [String] = []
        /// Owned wearables, ONE ENTRY PER COPY (2026-11-16: a piece can be bought again; each copy is worn by one Jelmiko at a time). A save from before holds each look once = 1 copy.
        var wearables: [String] = []
        /// Jelly id -> slot -> look.
        var worn: [String: [String: String]] = [:]
        var starterGiven = false
        /// Goods bought since the bag was last opened (the Bag button's badge).
        var newItems = 0
        /// (Unused: the first sketch of decor placement; kept so older saves decode.)
        var placed: [String] = []
        /// Decor placed in the room, with positions. Optional so a save written before decor existed still decodes (never reset the player's goods).
        var placedAt: [PlacedDecor]? = nil
        var nextDecorUID: Int? = nil
        /// Wearables won rather than bought (the winner medal). Optional: a save from before the wardrobe decodes without it.
        var awarded: [String]? = nil
        /// The hoodie / raincoat refund (WearLook.unlisted) was paid.
        var unlistedRefunded: Bool? = nil
        /// Rooms bought (RoomID raw values; home is always owned). Optional: an older save decodes without it.
        var rooms: [String]? = nil
        /// Where the Jelbies live now (nil = home).
        var room: String? = nil
        /// The placed decor of every room except the current one (`placedAt` is the current room's list).
        var stash: [String: [PlacedDecor]]? = nil
        /// The removed Garden's room price was refunded (once). Optional: older saves decode without it.
        var gardenRefunded: Bool? = nil
        /// Legacy: an earlier build handed out a starter stock of berries and pizza. Nothing is handed out now; the key stays so older saves still decode. Unused.
        var staplesGiven: Bool? = nil
        /// The retired sit-on furniture was removed and refunded (once; StoreBook+RetiredDecor.swift).
        var retiredDecorRefunded: Bool? = nil
        /// The retired gloves (Pink / Sky mittens, Boxing mitts) were removed and refunded (once; StoreBook+RetiredGloves.swift).
        var glovesRefunded: Bool? = nil
        /// The retired Honeybee antennae / Bunny-ear headbands were removed and refunded (once; StoreBook+RetiredHeadbands.swift).
        var headbandsRefunded: Bool? = nil
        /// The retired Puffer vest / Cable cardigan were taken off and refunded per copy (once; StoreBook+RetiredBodies.swift).
        var bodiesRefunded: Bool? = nil
        /// When each worn piece went on ("<character>|<slot>" -> seconds): the copy worn longest is the one a Wear moves when every copy is taken.
        var wornAt: [String: Double]? = nil
        /// Tricks owned by ONE Jelbie: character id -> VoiceTrick raw values (never renamed). Optional: older saves decode without it.
        var ownedTricks: [String: [String]]? = nil
        /// Tricks and skills bought for EVERYONE (VoiceTrick raw values, "ears"): every Jelbie has them, adopted ones too.
        var everyone: [String]? = nil
        /// The store-tricks migration (learned lessons and owned pages) ran.
        var tricksMigrated: Bool? = nil
        /// The Music Ears grandfather check (an Ears switch that was already on) ran once.
        var earsChecked: Bool? = nil
        /// The framed photos on the back wall (Room/WallPicture.swift; one for now, a list so more can come). Optional and nil until the first is hung: an older save decodes
        /// without it and nothing is written while the feature is unused.
        var wallPictures: [WallPicture]? = nil
        /// show-wardrobe-r1: what each Jelmiko (by character) wore AT HOME when the player started getting him ready for the Jelly Show ("<character>" -> slot -> look, an empty
        /// outfit is an empty dictionary). Present only between that moment and the way back home; a launch that finds one puts it back and clears it (`restoreEveryday`).
        var showHome: [String: [String: String]]? = nil
        var showHomeAt: [String: Double]? = nil
        /// show-flow-r1: the Jelmiko (character) being got ready while `showHome` is held, and each Jelmiko's last Show outfit ("<character>" -> slot -> look), put on again the next time
        /// the lobby opens (only pieces still owned). Optional: an older save decodes without them.
        var showWho: String? = nil
        var lastShow: [String: [String: String]]? = nil
        /// wardrobe-redesign-r1: the player's saved looks (a name and a slot -> look map each; StoreBook+Looks.swift). Optional: an older save decodes without them. Pieces are kept as raw strings, so a look that
        /// names a piece since removed from the game still decodes (it is just "missing" when the look is worn).
        var looks: [SavedLook]? = nil
        /// When each look (raw value) was last bought / put on (seconds): the Bag's "New" and "Worn lately" rows and what folds into "More". Optional; an older save is seeded from `wornAt` on load.
        var boughtAt: [String: Double]? = nil
        var wornLookAt: [String: Double]? = nil
        /// pickers-tricks-spring-r1: the Trick book's starred tricks (VoiceTrick raw values, at most 6; TrickFavourites). Optional: an older save decodes without it.
        var favouriteTricks: [String]? = nil
    }
    static let key = "StoreBook.v1"

    var saved = Saved()
    let wallet: DropsWallet
    /// Bumped on every change (views and the shoe set read it).
    var revision = 0          // (bumped by save() and by a pack entitlement change)

    @ObservationIgnored private let persists: Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let storeKey: String
    /// Listens for pack entitlement changes (StoreBook+Packs.swift) so a revoked piece comes off at once.
    @ObservationIgnored var packObserver: NSObjectProtocol?

    nonisolated deinit {}

    init(wallet: DropsWallet, persists: Bool = true, defaults: UserDefaults = .standard, key: String = StoreBook.key) {
        self.wallet = wallet; self.persists = persists; self.defaults = defaults; storeKey = key
        if persists, let s = SaveRecovery.decode(Saved.self, key: key, defaults: defaults) { saved = Self.migrateSoccer(s); saved.worn = Self.dedupeWorn(saved.worn, copies: Dictionary(saved.wearables.map { ($0, 1) }, uniquingKeysWith: +))
            let (kept, refund) = Self.dropUnlisted(saved)
            if kept.unlistedRefunded != saved.unlistedRefunded { saved = kept; if refund > 0 { wallet.add(refund, silent: true) }; save() }
            // 2026-11-01: the Roll trick is gone from the game; a bought Roll page is dropped silently and its 55 JellyCoins go back to the wallet
            let (noSeats, seatRefund) = Self.dropRetiredDecor(saved)
            if noSeats.retiredDecorRefunded != saved.retiredDecorRefunded { saved = noSeats; if seatRefund > 0 { wallet.add(seatRefund, silent: true) }; save() }
            // 2026-11-15: the toy car, kick scooter, frisbee and bubble machine are retired too. The pass above runs once per save, so this one has no flag:
            // it pays from the counts it removes (StoreBook+RetiredToys.swift), and the next load finds nothing
            let (noToys, toyRefund, toysChanged) = Self.dropRetiredToys(saved)
            if toysChanged { saved = noToys; if toyRefund > 0 { wallet.add(toyRefund, silent: true) }; save() }
            // 2026-11-16: the Ramen bowl, Mac & cheese and Fruit cup became hand-held foods: owned counts move to the replacement (StoreBook+RetiredFoods.swift; no flag, it moves the counts)
            let (newFoods, foodsChanged) = Self.convertRetiredFoods(saved)
            if foodsChanged { saved = newFoods; save() }
            // 2026-11-17: the Lint-guard spray is retired: each owned spray becomes a Mint soap bar (StoreBook+RetiredSupplies.swift; no flag, it moves the counts)
            let (newSupplies, suppliesChanged) = Self.convertRetiredSupplies(saved)
            if suppliesChanged { saved = newSupplies; save() }
            let (noGloves, gloveRefund) = Self.dropRetiredGloves(saved)
            if noGloves.glovesRefunded != saved.glovesRefunded { saved = noGloves; if gloveRefund > 0 { wallet.add(gloveRefund, silent: true) }; save() }
            let (noBands, bandRefund) = Self.dropRetiredHeadbands(saved)
            if noBands.headbandsRefunded != saved.headbandsRefunded { saved = noBands; if bandRefund > 0 { wallet.add(bandRefund, silent: true) }; save() }
            let (noBodies, bodiesRefund) = Self.dropRetiredBodies(saved)
            if noBodies.bodiesRefunded != saved.bodiesRefunded { saved = noBodies; if bodiesRefund > 0 { wallet.add(bodiesRefund, silent: true) }; save() }
            // 2026-11-22: the Ballet tutu is retired: taken off, out of the bag, each copy refunded (StoreBook+RetiredTutu.swift; no flag, it pays for what it removes)
            // 2026-11-23: the Pearl necklace, Flower lei and Coach whistle go the same way (one pass over `refundedLooks`)
            let (noTutu, tutuRefund, tutuChanged) = Self.dropRetiredRefunded(saved)
            if tutuChanged { saved = noTutu; if tutuRefund > 0 { wallet.add(tutuRefund, silent: true) }; save() }
            let (noChain, chainChanged) = Self.dropRetiredLooks(saved); if chainChanged { saved = noChain; save() }
            if saved.pages.contains("roll") { saved.pages.removeAll { $0 == "roll" }; wallet.add(55, silent: true); save() } }
        if migrateGarden() { save() }
        if persists { defaults.removeObject(forKey: "Garden.v1") }          // the removed Garden's plots
        seedWardrobeHistory()
        watchPackAccess()
        if saved.showHome != nil { restoreEveryday() }          // show-wardrobe-r1: the last run ended in the Show lobby or on the stage: the everyday outfits come back, once
    }

    /// The Garden was removed: seeds are refunded at their old prices, garden fruit dropped, the room unowned (250 Drops back once if it was bought) and the
    /// Jelbies moved home. Idempotent; true when anything changed.
    private func migrateGarden() -> Bool {
        var changed = false
        let seedPrices: [String: Int] = ["seed-daisy": 6, "seed-tulip": 8, "seed-rose": 12, "seed-strawberry": 10, "seed-blueberry": 10]
        var refund = 0
        for k in saved.counts.keys where k.hasPrefix("seed-") || k == "strawberry" || k == "gardenberries" {
            let n = max(saved.counts[k] ?? 0, 0)
            if k.hasPrefix("seed-") { refund += n * (seedPrices[k] ?? 8) }
            saved.counts[k] = nil; changed = true
        }
        if saved.room == "garden" { saved.room = nil; changed = true }
        if saved.stash?["garden"] != nil { saved.stash?["garden"] = nil; if saved.stash?.isEmpty == true { saved.stash = nil }; changed = true }
        if let r = saved.rooms, r.contains("garden") {
            saved.rooms = r.filter { $0 != "garden" }
            if saved.gardenRefunded != true { saved.gardenRefunded = true; refund += 250 }
            changed = true
        }
        if refund > 0 { wallet.add(refund, silent: true) }
        return changed
    }

    /// A look worn by more characters than there are copies of it stays only on the first ones (sorted key order). A look with no copy listed keeps one.
    static func dedupeWorn(_ worn: [String: [String: String]], copies: [String: Int]) -> [String: [String: String]] {
        var out = worn, seen: [String: Int] = [:]
        for k in worn.keys.sorted() {
            for (slot, look) in (worn[k] ?? [:]).sorted(by: { $0.key < $1.key }) {
                if WearLook(rawValue: look).map(Packs.isPackLook) == true { continue }          // (a pack piece is entitlement-owned: every Jelmiko may wear it)
                if seen[look, default: 0] >= max(copies[look] ?? 1, 1) { out[k]?[slot] = nil } else { seen[look, default: 0] += 1 }
            }
        }
        return out
    }

    func save() {
        revision += 1
        guard persists, let d = try? JSONEncoder().encode(saved) else { return }
        defaults.set(d, forKey: storeKey)
    }

    // MARK: starter

    /// First open: 500 Drops, once (never again, even at 0).
    @discardableResult
    func grantStarterIfNeeded() -> Bool {
        guard !saved.starterGiven else { return false }
        saved.starterGiven = true
        wallet.add(StoreTuning.starterDrops, silent: true)
        save()
        return true
    }

    // MARK: queries

    var newCount: Int { saved.newItems }
    func markSeen() { if saved.newItems != 0 { saved.newItems = 0; save() } }

    func count(_ id: String) -> Int { saved.counts[id] ?? 0 }
    func count(food id: String) -> Int { StoreCatalog.item(forFood: id).map { count($0.id) } ?? 0 }
    func owns(_ item: StoreItem) -> Bool {
        switch item.kind {
        case .trickPage:
            guard let t = item.trick else { return (saved.everyone ?? []).contains(item.id) }          // a skill for everyone (Music Ears)
            if TrickCatalog.def(t)?.scope == .everyone { return (saved.everyone ?? []).contains(t.rawValue) }
            let r = rosterCharacters()
            return !r.isEmpty && r.allSatisfy { knows(t, character: $0) }
        case .shoes, .wear: return item.wear.map { copies($0) > 0 } ?? false
        case .room: return item.room.map { ownsRoom($0) } ?? false
        case .toy: return ownsToy(item.id.hasPrefix("toy-") ? String(item.id.dropFirst(4)) : item.id)          // (the same "toy-<id>" count the Play picker reads)
        default: return count(item.id) > 0
        }
    }
    /// How many the player has ("owned xN"); 1 for a unique thing they own.
    func owned(_ item: StoreItem) -> Int { item.isWearable ? (item.wear.map { copies($0) } ?? 0) : item.unique ? (owns(item) ? 1 : 0) : count(item.id) }
    func hasPage(_ t: VoiceTrick) -> Bool { t.isStarter || saved.pages.contains(t.rawValue) }          // (legacy page ownership; the migration reads it)

    // MARK: tricks (Store/TrickCatalog.swift)

    /// The characters in the room (JellyRoster ids); GameCare sets it. A per-Jelbie trick counts as "owned" in the Shop when all of them have it.
    @ObservationIgnored var rosterCharacters: () -> [Int] = { [0] }
    /// Does this CHARACTER know `t`? Defaults, plus owned by him, plus owned for everyone (so a newly adopted Jelbie is covered at once).
    func knows(_ t: VoiceTrick, character: Int) -> Bool {
        if t == .hug { return BestHug.isUnlocked(for: character) }
        if PackAccess.grants(t) { return true }          // (a premium pack's trick: the entitlement, for every Jelmiko)          // (the best-friends hug: not bought, not a default)
        return TrickCatalog.isDefault(t) || (saved.everyone ?? []).contains(t.rawValue) || (saved.ownedTricks?["\(character)"] ?? []).contains(t.rawValue)
    }
    /// Where a trick comes from for this character (nil = a default or not known): the show menu's tag.
    func trickScope(_ t: VoiceTrick, character: Int) -> TrickScope? {
        if (saved.everyone ?? []).contains(t.rawValue) || PackAccess.grants(t) { return .everyone }
        if (saved.ownedTricks?["\(character)"] ?? []).contains(t.rawValue) { return .perJelbie }
        return nil
    }
    /// Everything a character can do, in enum order.
    func knownTricks(character: Int) -> [VoiceTrick] { VoiceTrick.allCases.filter { knows($0, character: character) } }
    /// Gives a trick to one character (migration, tests, capture aids). No coins.
    func grantTrick(_ t: VoiceTrick, to character: Int) {
        var o = saved.ownedTricks ?? [:]
        var l = o["\(character)"] ?? []
        guard !l.contains(t.rawValue) else { return }
        l.append(t.rawValue); o["\(character)"] = l; saved.ownedTricks = o; save()
    }
    func grantTrickToEveryone(_ t: VoiceTrick) { grantEveryone(t.rawValue) }
    func grantEveryone(_ key: String) {
        var e = saved.everyone ?? []
        guard !e.contains(key) else { return }
        e.append(key); saved.everyone = e; save()
    }

    // MARK: Music Ears (a skill bought once for everyone; Audio/EarsListener.swift)

    var hasEars: Bool { (saved.everyone ?? []).contains(TrickCatalog.earsID) }
    /// First launch of the build that sells Music Ears: an Ears switch that was already ON counts as owned (once; later switching it off changes nothing).
    func grandfatherEars(wasOn: Bool) {
        guard saved.earsChecked != true else { return }
        saved.earsChecked = true
        if wasOn, !hasEars { var e = saved.everyone ?? []; e.append(TrickCatalog.earsID); saved.everyone = e }
        save()
    }
    /// Buys a trick from the Shop. A per-Jelbie trick needs the `character` it is for.
    @discardableResult
    func buyTrick(_ t: VoiceTrick, for character: Int?) -> BuyResult {
        guard let def = TrickCatalog.def(t) else { return .unknown }
        switch def.scope {
        case .everyone:
            if (saved.everyone ?? []).contains(t.rawValue) { return .alreadyOwned }
        case .perJelbie:
            guard let c = character else { return .unknown }
            if knows(t, character: c) { return .alreadyOwned }
        }
        guard wallet.spend(def.price) else { return .notEnough }
        if def.scope == .everyone { grantTrickToEveryone(t) } else if let c = character { grantTrick(t, to: c) }
        saved.newItems += 1
        save()
        return .bought
    }
    /// The one-time move from the lesson books: every learned trick becomes owned by THAT Jelbie, every owned page by everyone on the roster.
    /// `learned` lists, per character, the tricks that Jelbie had learned. Idempotent. Coins and the lessons themselves are untouched.
    func migrateTricks(learned: [Int: [VoiceTrick]], roster: [Int]) {
        guard saved.tricksMigrated != true else { return }
        for (c, list) in learned { for t in list where t != .come { grantTrick(t, to: c) } }
        for p in saved.pages { if let t = VoiceTrick(rawValue: p) { for c in roster { grantTrick(t, to: c) } } }
        saved.tricksMigrated = true
        save()
    }
    func ownsLook(_ l: WearLook) -> Bool { copies(l) > 0 || PackAccess.grants(l) }          // (a pack piece is owned by the entitlement, never by a copy)
    /// How many copies of a wearable the player owns.
    func copies(_ l: WearLook) -> Int { saved.wearables.reduce(0) { $0 + ($1 == l.rawValue ? 1 : 0) } }
    /// Foods the player can feed now (count > 0), in catalogue order.
    var snacks: [(item: StoreItem, count: Int)] {
        StoreCatalog.items.compactMap { i in i.food != nil && i.kind != .drink && count(i.id) > 0 ? (i, count(i.id)) : nil }          // (drinks are offered in the Drink picker)
    }

    // MARK: buy / use

    @discardableResult
    func buy(_ id: String) -> BuyResult {
        guard let item = StoreCatalog.item(id) else { return .unknown }
        if item.awarded { return .unknown }               // earned, never sold
        if item.kind == .trickPage {          // (a per-Jelbie trick needs buyTrick(_:for:))
            if let t = item.trick { return buyTrick(t, for: nil) }
            guard item.scope == .everyone else { return .unknown }
            if owns(item) { return .alreadyOwned }
            guard wallet.spend(item.price) else { return .notEnough }
            grantEveryone(item.id); saved.newItems += 1; save()
            return .bought
        }
        if item.unique, !item.isWearable, owns(item) { return .alreadyOwned }          // (a wearable can be bought again: one more copy)
        guard wallet.spend(item.price) else { return .notEnough }
        switch item.kind {
        case .trickPage: break
        case .shoes, .wear: if let w = item.wear { saved.wearables.append(w.rawValue); saved.boughtAt = (saved.boughtAt ?? [:]).merging([w.rawValue: Date().timeIntervalSince1970]) { $1 } }
        case .room: if let r = item.room { saved.rooms = (saved.rooms ?? []) + [r.rawValue] }
        default: saved.counts[id, default: 0] += 1
        }
        saved.newItems += 1
        save()
        return .bought
    }

    /// Uses up one of `id`; false when there is none.
    @discardableResult
    func use(_ id: String) -> Bool {
        guard count(id) > 0 else { return false }
        saved.counts[id, default: 1] -= 1
        if saved.counts[id] == 0 { saved.counts[id] = nil }
        save()
        return true
    }
    /// Test / capture hook: adds goods without paying.
    func grant(_ id: String, _ n: Int = 1) {
        guard let item = StoreCatalog.item(id) else { return }
        switch item.kind {
        case .trickPage: if item.trick == nil { grantEveryone(item.id) } else if let t = item.trick { if TrickCatalog.def(t)?.scope == .perJelbie { for c in rosterCharacters() { grantTrick(t, to: c) } } else { grantTrickToEveryone(t) } }
        case .shoes, .wear: if let w = item.wear { while copies(w) < max(n, 1) { saved.wearables.append(w.rawValue); saved.boughtAt = (saved.boughtAt ?? [:]).merging([w.rawValue: Date().timeIntervalSince1970]) { $1 } } }          // (at least n copies)
        case .room: if let r = item.room, !ownsRoom(r) { saved.rooms = (saved.rooms ?? []) + [r.rawValue] }
        default: saved.counts[id, default: 0] += n
        }
        save()
    }

    /// A play toy (Toys/PlayToy.swift) is owned: a count under "toy-<id>" (no catalogue item needed, so no save change).
    func addToyCount(_ key: String) { saved.counts[key, default: 0] += 1; save() }

    // MARK: awards

    /// A first place on the Circuit: the winner medal is awarded (once) and can then be worn. True when it is new.
    @discardableResult
    func awardMedal() -> Bool {
        let m = WearLook.medal
        guard !ownsLook(m) else { return false }
        saved.wearables.append(m.rawValue)
        saved.awarded = (saved.awarded ?? []) + [m.rawValue]
        saved.newItems += 1
        save()
        return true
    }

    // MARK: wearing

    /// The fitting room: a piece tried on one Jelly before it is bought (never saved, never owned). Every reader of `worn` sees it, so the real
    /// renderers draw the try-on with no extra render code.
    @ObservationIgnored var fitting: (jelly: Int, look: WearLook)?
    /// Slot in the room -> CHARACTER (JellyRoster): what a Jelbie wears is saved by character, so it follows him when the roster changes.
    /// GameCare sets it from its profiles; identity (the default roster) otherwise.
    @ObservationIgnored var characterOf: (Int) -> Int = { $0 }
    private func wornKey(_ jelly: Int) -> String { "\(characterOf(jelly))" }

    func worn(_ jelly: Int, _ slot: WearSlot) -> WearLook? {
        if let f = fitting, f.jelly == jelly, f.look.slot == slot { return f.look }
        return saved.worn[wornKey(jelly)]?[slot.rawValue].flatMap(WearLook.init(rawValue:))
    }
    /// The room slot whose SAVED outfit has this look on (not the fitting try-on), if any.
    func wearer(_ look: WearLook, among count: Int = 3) -> Int? { wearers(look, among: count).first }
    /// Every room slot whose SAVED outfit has this look on, the one who has worn it longest first.
    func wearers(_ look: WearLook, among count: Int = 3) -> [Int] {
        let keys = wearerKeys(look)
        return (0..<count).filter { keys.contains(wornKey($0)) }.sorted { (keys.firstIndex(of: wornKey($0)) ?? 0) < (keys.firstIndex(of: wornKey($1)) ?? 0) }
    }
    /// The CHARACTERS (JellyRoster ids) wearing this look, longest-worn first. Includes a Jelmiko away at the Camp, who keeps what he left home in.
    func wearerCharacters(_ look: WearLook) -> [Int] { wearerKeys(look).compactMap { Int($0) } }
    /// The characters (saved outfits) wearing this look, longest-worn first.
    private func wearerKeys(_ look: WearLook) -> [String] {
        let slot = look.slot.rawValue
        return saved.worn.compactMap { k, o in o[slot] == look.rawValue ? k : nil }
            .sorted { (saved.wornAt?["\($0)|\(slot)"] ?? 0, $0) < (saved.wornAt?["\($1)|\(slot)"] ?? 0, $1) }
    }
    /// Copies nobody is wearing.
    func freeCopies(_ look: WearLook) -> Int { Packs.isPackLook(look) ? (PackAccess.grants(look) ? 1 : 0) : max(copies(look) - wearerKeys(look).count, 0) }          // (a pack piece is never "all worn": any Jelmiko can wear it)
    /// The CHARACTER (JellyRoster id) who would lose `look` if it went on `jelly` now: nil when `jelly` already wears it or a copy is free.
    func wearVictim(_ look: WearLook, for jelly: Int) -> Int? {
        guard !Packs.isPackLook(look), ownsLook(look), saved.worn[wornKey(jelly)]?[look.slot.rawValue] != look.rawValue, freeCopies(look) == 0 else { return nil }
        return wearerKeys(look).first { $0 != wornKey(jelly) }.flatMap { Int($0) }
    }
    /// Puts a look on a Jelly (must be owned). Replaces whatever he wore in that slot. Each copy is worn by one Jelly: with none free, the copy worn longest
    /// by someone else moves to this one (ask `wearVictim` first to say so).
    @discardableResult
    func wear(_ look: WearLook, on jelly: Int) -> Bool {
        guard ownsLook(look) else { return false }
        let me = wornKey(jelly), slot = look.slot.rawValue
        if saved.worn[me]?[slot] == look.rawValue { return true }
        var others = wearerKeys(look).filter { $0 != me }
        while !Packs.isPackLook(look), others.count >= copies(look), !others.isEmpty {
            let k = others.removeFirst()
            saved.worn[k]?[slot] = nil; saved.wornAt?["\(k)|\(slot)"] = nil
        }
        saved.worn[me, default: [:]][slot] = look.rawValue
        var at = saved.wornAt ?? [:]
        at["\(me)|\(slot)"] = max(Date().timeIntervalSince1970, (at.values.max() ?? 0) + 0.001)
        saved.wornAt = at
        saved.wornLookAt = (saved.wornLookAt ?? [:]).merging([look.rawValue: Date().timeIntervalSince1970]) { $1 }
        save()
        return true
    }
    /// Everything one Jelly wears, by slot (slots with nothing are absent).
    func outfit(_ jelly: Int) -> [WearSlot: WearLook] {
        var o: [WearSlot: WearLook] = [:]
        for s in WearSlot.allCases { if let l = worn(jelly, s) { o[s] = l } }
        return o
    }
    func takeOff(_ slot: WearSlot, from jelly: Int) {
        saved.worn[wornKey(jelly)]?[slot.rawValue] = nil
        saved.wornAt?["\(wornKey(jelly))|\(slot.rawValue)"] = nil
        save()
    }

    // MARK: the Jelly Show wardrobe (show-wardrobe-r1)
    // What a Jelmiko is dressed in FOR the show is a show outfit only. Everyone's everyday outfits are remembered (and saved) before the first change, and put back on
    // every way out. The whole wardrobe is remembered, not just the contestant's: a Dress up piece that is worn at home by a housemate moves to the contestant, and goes back.

    /// Remembers what everyone wears now (and `jelly`, who may wear nothing). Does nothing while a memory is held (the first one is the true one).
    func rememberEveryday(_ jelly: Int) {
        guard saved.showHome == nil else { return }
        var home = saved.worn
        if home[wornKey(jelly)] == nil { home[wornKey(jelly)] = [:] }
        saved.showHome = home; saved.showHomeAt = saved.wornAt ?? [:]; saved.showWho = wornKey(jelly)
        save()
    }
    /// The lobby opens on `jelly`: his last Show outfit goes back on (owned pieces only), as a show outfit (the everyday one is remembered already and comes back on the way out).
    /// Returns whether anything was put on. Does nothing when there is no last outfit.
    @discardableResult
    func prefillShowOutfit(_ jelly: Int) -> Bool {
        guard saved.showHome != nil, let last = saved.lastShow?[wornKey(jelly)], !last.isEmpty else { return false }
        let looks = last.values.compactMap(WearLook.init(rawValue:)).filter { ownsLook($0) }
        guard !looks.isEmpty else { return false }
        for s in WearSlot.allCases { takeOff(s, from: jelly) }
        for l in looks { wear(l, on: jelly) }
        return true
    }
    var hasEveryday: Bool { saved.showHome != nil }
    /// Puts the remembered everyday outfits back and forgets them (never twice). No-op when nothing is remembered.
    func restoreEveryday() {
        guard let home = saved.showHome else { return }
        let at = saved.showHomeAt ?? [:]
        if let who = saved.showWho {          // what he wore for the show (when it differs from home) is his last Show outfit
            let now = saved.worn[who] ?? [:]
            if now != (home[who] ?? [:]) { var l = saved.lastShow ?? [:]; l[who] = now; saved.lastShow = l }
        }
        saved.showHome = nil; saved.showHomeAt = nil; saved.showWho = nil
        for (k, o) in home { saved.worn[k] = o }
        saved.worn = saved.worn.filter { !$0.value.isEmpty || home[$0.key] != nil }
        saved.wornAt = at.isEmpty && saved.wornAt == nil ? nil : at
        save()
    }

    // MARK: decor

    var placedDecor: [PlacedDecor] { saved.placedAt ?? [] }
    var roomUnitsUsed: Int { placedDecor.reduce(0) { $0 + $1.kind.spec.units } }
    /// How many of `id` stand in a room: this room and every other (a single owned cushion sits in one room at a time).
    func placedCount(_ id: String) -> Int {
        placedDecor.filter { $0.kind.storeID == id }.count + (saved.stash ?? [:]).values.reduce(0) { $0 + $1.filter { $0.kind.storeID == id }.count }
    }
    /// Owned and not in the room.
    func unplaced(_ id: String) -> Int { max(count(id) - placedCount(id), 0) }
    func canPlace(_ item: StoreItem, dev: Bool = false) -> Bool {
        guard let k = item.decor, dev || !k.isPlayOnly, unplaced(item.id) > 0, roomUnitsUsed + k.spec.units <= StoreTuning.roomCapacity else { return false }
        return DecorPlacement.findSpot(k, among: placedDecor) != nil
    }
    /// Why a piece cannot be placed (nil = it can).
    func placeBlocker(_ item: StoreItem) -> String? {
        guard let k = item.decor else { return "Not decor" }
        if k.isPlayOnly { return "It comes out when you play" }
        if unplaced(item.id) == 0 { return "All of them are in the room" }
        if roomUnitsUsed + k.spec.units > StoreTuning.roomCapacity { return "The room is full. Put something away first." }
        if DecorPlacement.findSpot(k, among: placedDecor) == nil { return "No free floor for it. Move something." }
        return nil
    }

    /// Puts one of `id` on the floor at the free spot. nil = cannot.
    @discardableResult
    func place(_ id: String, dev: Bool = false) -> PlacedDecor? {          // (`dev`: the capture aids and tests may place the play-only soccer net; the player's routes never do)
        guard let item = StoreCatalog.item(id), canPlace(item, dev: dev), let k = item.decor, let at = DecorPlacement.findSpot(k, among: placedDecor) else { return nil }
        let uid = (saved.nextDecorUID ?? 1)
        saved.nextDecorUID = uid + 1
        let p = PlacedDecor(uid: uid, kind: k, x: at.x, z: at.y)
        saved.placedAt = placedDecor + [p]
        save()
        return p
    }
    /// Load-time fix-up: slides saved at a spot the rules now refuse move to the nearest valid one. True = something moved.
    @discardableResult
    func refitSlides() -> Bool {
        guard let list = saved.placedAt, let fixed = DecorPlacement.refitSlides(list) else { return false }
        saved.placedAt = fixed
        save()
        return true
    }
    /// Moves a placed piece to `at` when the spot is valid (the finger's drag); false = not there.
    @discardableResult
    func move(_ uid: Int, to at: SIMD2<Float>) -> Bool {
        guard var list = saved.placedAt, let i = list.firstIndex(where: { $0.uid == uid }) else { return false }
        guard DecorPlacement.isValid(list[i].kind, at: at, among: list, ignoring: uid, quarter: list[i].quarter) else { return false }
        list[i].x = at.x; list[i].z = at.y
        saved.placedAt = list
        save()
        return true
    }
    /// Turns a placed piece a quarter turn, nudged to the nearest spot where it fits; false = it fits nowhere near (nothing changes).
    @discardableResult
    func rotate(_ uid: Int) -> Bool {
        guard var list = saved.placedAt, let i = list.firstIndex(where: { $0.uid == uid }) else { return false }
        let q = (list[i].quarter + 1) & 3
        guard let at = DecorPlacement.spotAfterTurn(list[i].kind, at: list[i].at, quarter: q, among: list, ignoring: uid) else { return false }
        list[i].x = at.x; list[i].z = at.y; list[i].turns = q
        saved.placedAt = list
        save()
        return true
    }
    /// A rolling ball came to rest: its piece stays where it stopped (no checks: the ball only rolls on free floor).
    func setPosition(_ uid: Int, _ at: SIMD2<Float>) {
        guard var list = saved.placedAt, let i = list.firstIndex(where: { $0.uid == uid }) else { return }
        list[i].x = at.x; list[i].z = at.y
        saved.placedAt = list
        save()
    }
    /// Back into the bag.
    func putAway(_ uid: Int) {
        guard var list = saved.placedAt, let i = list.firstIndex(where: { $0.uid == uid }) else { return }
        list.remove(at: i)
        saved.placedAt = list
        save()
    }
    /// Everything in THIS room back into the bag (the other rooms keep their furniture).
    func putAwayAll() { if !placedDecor.isEmpty { saved.placedAt = []; save() } }
    /// The beanbag perk is on.
    var beanbagPlaced: Bool { placedDecor.contains { $0.kind == .beanbag } }

    // MARK: rooms

    /// The room the Jelbies live in (home until they move).
    var currentRoom: RoomID { saved.room.flatMap(RoomID.init(rawValue:)) ?? .home }
    func ownsRoom(_ id: RoomID) -> Bool { id == .home || (saved.rooms ?? []).contains(id.rawValue) }
    /// Home first, then the bought rooms in catalogue order.
    var ownedRooms: [RoomID] { RoomID.allCases.filter { ownsRoom($0) } }
    /// Moves the Jelbies into an owned room: this room's decor is stashed and the new room's comes back (an unvisited room is empty).
    @discardableResult
    func moveIn(_ id: RoomID) -> Bool {
        guard id != .cafe, id != .beach, ownsRoom(id) else { return false }          // the café is a visit, never a home
        let cur = currentRoom
        guard id != cur else { return true }
        var stash = saved.stash ?? [:]
        stash[cur.rawValue] = placedDecor
        saved.placedAt = stash[id.rawValue] ?? []
        stash[id.rawValue] = nil
        saved.stash = stash.isEmpty ? nil : stash
        saved.room = id == .home ? nil : id.rawValue
        save()
        return true
    }
}

extension StoreBook.Saved {
    /// Every key is optional on read: a save from an older build (or one missing a field) keeps what it has and never resets the player's goods.
    enum CodingKeys: String, CodingKey {
        case counts, pages, wearables, worn, starterGiven, newItems, placed, placedAt, nextDecorUID, awarded, unlistedRefunded, rooms, room, stash
        case gardenRefunded, staplesGiven, retiredDecorRefunded, glovesRefunded, headbandsRefunded, bodiesRefunded, wornAt, ownedTricks, everyone, tricksMigrated, earsChecked
        case wallPictures, showHome, showHomeAt
        case showWho, lastShow          // (listed since wardrobe-redesign-r1: they were declared but never written, so a relaunch lost the last Show outfit)
        case looks, boughtAt, wornLookAt          // wardrobe-redesign-r1: saved looks and the wardrobe history
        case favouriteTricks
    }
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        counts = c.value(.counts, counts); pages = c.value(.pages, pages); wearables = c.value(.wearables, wearables); worn = c.value(.worn, worn)
        starterGiven = c.value(.starterGiven, starterGiven); newItems = c.value(.newItems, newItems); placed = c.value(.placed, placed)
        placedAt = c.value(.placedAt, placedAt); nextDecorUID = c.value(.nextDecorUID, nextDecorUID); awarded = c.value(.awarded, awarded)
        unlistedRefunded = c.value(.unlistedRefunded, unlistedRefunded); rooms = c.value(.rooms, rooms); room = c.value(.room, room); stash = c.value(.stash, stash)
        gardenRefunded = c.value(.gardenRefunded, gardenRefunded); staplesGiven = c.value(.staplesGiven, staplesGiven)
        retiredDecorRefunded = c.value(.retiredDecorRefunded, retiredDecorRefunded); glovesRefunded = c.value(.glovesRefunded, glovesRefunded); headbandsRefunded = c.value(.headbandsRefunded, headbandsRefunded)
        bodiesRefunded = c.value(.bodiesRefunded, bodiesRefunded); wornAt = c.value(.wornAt, wornAt)
        ownedTricks = c.value(.ownedTricks, ownedTricks); everyone = c.value(.everyone, everyone); tricksMigrated = c.value(.tricksMigrated, tricksMigrated)
        earsChecked = c.value(.earsChecked, earsChecked)
        wallPictures = c.value(.wallPictures, wallPictures)
        showHome = c.value(.showHome, showHome); showHomeAt = c.value(.showHomeAt, showHomeAt)
        showWho = c.value(.showWho, showWho); lastShow = c.value(.lastShow, lastShow)
        looks = c.value(.looks, looks); boughtAt = c.value(.boughtAt, boughtAt); wornLookAt = c.value(.wornLookAt, wornLookAt)
        favouriteTricks = c.value(.favouriteTricks, favouriteTricks)
        // a play-only piece (the soccer net) is never in a room: one placed by an older save is put away (still owned, nothing else touched)
        if let l = placedAt, l.contains(where: { $0.kind.isPlayOnly }) { placedAt = l.filter { !$0.kind.isPlayOnly } }
        if let st = stash, st.values.contains(where: { $0.contains { $0.kind.isPlayOnly } }) { stash = st.mapValues { $0.filter { !$0.kind.isPlayOnly } } }
    }
}
