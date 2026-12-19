//
//  HUDControls.swift
//  The one main HUD control (the paw, side of the screen) as a pure model: with nobody highlighted it serves the GROUP
//  (Feed, Drink, Play, Bedtime / Naptime, Come here for everyone); with a Jelbie highlighted it serves HIM (Dress, Clean, Compete, Come here).
//  CareMenu draws it; the tests drive it headless.
//

import SwiftUI

enum HUDMode: Equatable { case group, individual(Int) }

enum HUDItem: String, CaseIterable {           // the raw value is the accessibility identifier
    case callAll = "hud-call-all", feed = "care-feed", drink = "care-water", play = "hud-play", bedtime = "hud-bedtime"
    case come = "hud-come", dress = "hud-dress", clean = "care-clean", tricks = "hud-tricks", compete = "hud-compete"
}

enum HUDRoute: Equatable {
    case none, picker(ConsumableKind), bag(BagSheet.BagTab, who: Int), town(TownScreen, who: Int), competeChips, trickChips
}

@MainActor
enum HUDMenu {
    /// `.individual(id)` when a Jelbie is highlighted (a settled pick, or a draw in progress), else `.group`.
    static func mode(_ care: GameCare) -> HUDMode {
        if let id = care.select.highlighted ?? care.select.selectedID, care.jelly(id) != nil { return .individual(id) }
        return .group
    }

    /// The bottom-centre "Come here" pill (calls everyone): only with nobody highlighted, roaming, and nothing else going on (bath, meal, trip, race, outing, guest cut-scenes).
    static func callAllAvailable(_ care: GameCare) -> Bool {
        mode(care) == .group && care.focus.phase == .roaming && !care.bath.active && !care.tripActive && !care.raceBusy && !care.trayOut
            && !care.cafe.active && !care.arranging
    }

    /// The rows to draw: `items`, without the group's Come here row unless it is available (nobody highlighted, roaming, nothing else going on).
    static func visibleItems(_ mode: HUDMode, care: GameCare) -> [HUDItem] {
        items(mode).filter { $0 != .callAll || callAllAvailable(care) }
    }

    /// Top to bottom. Five rows in the group menu, four in his (Come here last, nearest the thumb). Feed and Drink are the group's: a hungry / thirsty bubble drops the highlight and opens them there.
    static func items(_ mode: HUDMode) -> [HUDItem] {
        switch mode {
        case .group: return [.feed, .drink, .play, .bedtime, .callAll]
        case .individual: return [.dress, .clean, .tricks, .compete, .come]
        }
    }

    static func title(_ i: HUDItem, _ mode: HUDMode, care: GameCare) -> String {
        var name: String?
        if case .individual(let id) = mode { name = care.jelly(id)?.name }
        switch i {
        case .callAll: return "Come Here"
        case .feed: return name.map { "Feed \($0)" } ?? "Feed"
        case .come: return "Come Here"
        case .drink: return name.map { "Water \($0)" } ?? "Drink"
        case .play: return "Play"
        case .bedtime: return bedtimeTitle(phase: DayClock.shared.phase)
        case .dress: return "Dress"
        case .clean: return "Clean"
        case .tricks: return "Tricks"
        case .compete: return "Compete"
        }
    }

    /// The sleep button reads Naptime by day (morning, day) and Bedtime in the evening and at night; same icon and action.
    static func bedtimeTitle(phase: DayPhase) -> String { phase == .morning || phase == .day ? "Naptime" : "Bedtime" }

    /// What VoiceOver reads: the visible title (Voice Control matches on it). Who Come Here is for goes in `extraHint`.
    static func spokenLabel(_ i: HUDItem, _ mode: HUDMode, care: GameCare) -> String {
        title(i, mode, care: care)
    }

    /// The extra context that used to sit in the label: who Come Here calls.
    static func extraHint(_ i: HUDItem, _ mode: HUDMode, care: GameCare) -> String? {
        if i == .callAll { return "Calls everyone over" }
        if i == .come, case .individual(let id) = mode, let name = care.jelly(id)?.name { return "Calls \(name) over" }
        return nil
    }

    private static func sym(_ name: String, _ fallback: String) -> String { UIImage(systemName: name) != nil ? name : fallback }
    static func symbol(_ i: HUDItem) -> String {
        switch i {
        case .callAll: return sym("hand.wave.fill", "hand.raised.fill")
        case .feed: return "fork.knife"
        case .come: return sym("hand.wave.fill", "hand.raised.fill")
        case .drink: return CareMenu.waterSymbol
        case .play: return sym("teddybear.fill", "soccerball")
        case .bedtime: return "moon.zzz.fill"
        case .dress: return "tshirt.fill"
        case .clean: return CareMenu.cleanSymbol
        case .tricks: return sym("sparkles", "star.fill")
        case .compete: return CareMenu.raceSymbol
        }
    }

    static func enabled(_ i: HUDItem, _ mode: HUDMode, care: GameCare) -> Bool {
        let id: Int = { if case .individual(let n) = mode { return n }; return care.targetJelly }()
        switch i {
        case .feed, .drink: return !care.trayOut && !care.bath.active && !care.tripActive
        case .clean: return care.canClean(jelly: id)
        case .callAll: return callAllAvailable(care)
        case .come: return care.focus.phase == .roaming && !care.bath.active && !care.tripActive && !care.raceBusy
        case .compete: return care.canRace(jelly: id) || care.canShow(jelly: id)
        case .bedtime: return !care.raceBusy && !care.trayOut && !care.bath.active
        case .play, .dress, .tricks: return true          // (Tricks can always be opened: the chips say why one cannot run now)
        }
    }

    /// Why a row is disabled, in words for VoiceOver (nil = it is enabled). Mirrors `enabled`.
    static func disabledReason(_ i: HUDItem, _ mode: HUDMode, care: GameCare) -> String? {
        guard !enabled(i, mode, care: care) else { return nil }
        let id: Int = { if case .individual(let n) = mode { return n }; return care.targetJelly }()
        switch i {
        case .feed, .drink: return care.trayOut ? "Food is already out" : care.tripActive ? care.tripMealLine : "Not while cleaning"
        case .clean:
            if care.bath.active { return "Already cleaning" }
            if care.trayOut { return "Not while food is out" }
            if care.tripActive { return "Not while racing" }
            if care.focus.isActive { return "Not in the close-up" }
            return "Not available right now"
        case .callAll: return "Not right now"
        case .come:
            if care.focus.isActive { return "Already in the close-up" }
            if care.bath.active { return "Not while cleaning" }
            return "Not while racing"
        case .compete: return care.raceBlocker(jelly: id) ?? care.showBlocker(jelly: id) ?? "Not available right now"
        case .bedtime:
            if care.raceBusy { return "Already racing" }
            if care.trayOut { return "Food is already out" }
            return "Not while cleaning"
        case .play: return care.playBlocker
        case .dress, .tricks: return nil
        }
    }

    /// Runs a care action, or returns the UI route the screen must open.
    @discardableResult
    static func perform(_ i: HUDItem, _ mode: HUDMode, care: GameCare) -> HUDRoute {
        let id: Int = { if case .individual(let n) = mode { return n }; return care.targetJelly }()
        #if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
        if i == .callAll || i == .come { StuckDetector.shared.noteTap("come", care: care) }          // (no-stuck-r1: the dev stuck detector's "a tap that did nothing")
        #endif
        switch i {
        case .callAll: care.comeHereEveryone(); return .none
        case .feed: return .picker(.food)
        case .drink: return .picker(.drink)
        case .play: return .picker(.toy)          // the toy picker (the same sliding strip as Feed); the bag's Toys tab is still the place to put toys in the room
        case .dress: return .bag(.wear, who: id)
        case .bedtime: care.bedtimeAll(); care.clearHighlight(); return .none
        case .clean: care.requestClean(jelly: id); return .none
        case .come: care.comeHere(jelly: id); return .none
        case .compete: return .competeChips
        case .tricks: return .trickChips
        }
    }

    static func compete(_ dest: TownScreen, id: Int) -> HUDRoute { .town(dest, who: id) }
}

