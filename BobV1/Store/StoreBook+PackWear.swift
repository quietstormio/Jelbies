//
//  StoreBook+PackWear.swift
//  Wearing an OWNED pack piece from the premium store's pack page, by CHARACTER (JellyRoster id). The store is opened over the Shop and uses the LIVE book (`care.store`): it used to
//  keep a second `StoreBook` on the same UserDefaults key, so a worn piece was written under the live book's feet (lost on the live book's next save, never seen by the room).
//  The live book's slots map to characters through `characterOf`; the store knows the character, so these helpers pin that mapping for the one call.
//

import Foundation

extension StoreBook {
    /// What `character` wears in `slot` (the saved outfit; no fitting try-on).
    func wornPack(_ character: Int, _ slot: WearSlot) -> WearLook? {
        saved.worn[String(character)]?[slot.rawValue].flatMap(WearLook.init(rawValue:))
    }

    /// Puts an owned pack piece on `character`. False (and nothing changes) when the piece is not entitled, so a try-on of a pack that is not owned can never reach the save.
    @discardableResult
    func wearPack(_ look: WearLook, character: Int) -> Bool {
        guard Packs.isPackLook(look), PackAccess.grants(look) else { return false }
        let map = characterOf
        characterOf = { _ in character }
        defer { characterOf = map }
        return wear(look, on: 0)
    }

    /// Takes `slot` off `character`.
    func takeOffPack(_ slot: WearSlot, character: Int) {
        let map = characterOf
        characterOf = { _ in character }
        defer { characterOf = map }
        takeOff(slot, from: 0)
    }
}
