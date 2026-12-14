//
//  GameCare+BackgroundClose.swift
//  Owner 2026-12-14: "if I close the game with a menu up when I return make it be closed ... The menu should be down when I leave."
//  When the scene goes to `.background` (never `.inactive`: Control Centre / a notification pull must not close anything) every menu, sheet, panel and picker is put away at once, with no animation,
//  so the return cover shows a clean room. Left alone: a real-money purchase in progress, a race / Show / volleyball match (their own pause logic), meals and baths (they resume).
//

import SwiftUI
import UIKit

/// The game screen's open panels, as plain values, so "close everything" is one testable function.
struct HomePanelState: Equatable {
    var menuOpen = false
    var rosterOpen = false
    var bookOpen = false
    var soundOpen = false
    var bagOpen = false
    var settingsOpen = false
    var a11yOpen = false
    var extrasOpen = false
    var openPicker: ConsumableKind?
    var profileWho: Int?
    var town: TownScreen?

    /// `purchasing`: a StoreKit purchase is in flight, so the Town / Shop / Spring screen it is bought on stays. `competing`: a race / Show / volleyball match is on (its own pause logic): nothing is touched.
    mutating func closeForBackground(purchasing: Bool, competing: Bool) {
        guard !competing else { return }
        menuOpen = false; rosterOpen = false; bookOpen = false; soundOpen = false; bagOpen = false
        settingsOpen = false; a11yOpen = false; extrasOpen = false; openPicker = nil; profileWho = nil
        if !purchasing { town = nil }
    }
}

extension GameCare {
    /// A match is on: the race / Show / volleyball pause logic owns the screen.
    var competitionOn: Bool { race.active || show.active || volley.active }

    /// The care-side panels (they live on the model, not in the screen's state): trophy card + plate, the wall-photo album, Photo mode, the voice notice sheet, the keyboard.
    func closePanelsForBackground() {
        guard !competitionOn else { return }
        var t = Transaction(animation: nil); t.disablesAnimations = true
        withTransaction(t) {
            trophyFocusID = nil; trophyCardOpen = false
            wallAlbumOpen = false
            voice.dismissNotice()
            PhotoMode.shared.albumOpen = false
        }
        if PhotoMode.shared.active { PhotoMode.shared.closeNow() }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
