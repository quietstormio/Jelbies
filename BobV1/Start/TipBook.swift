//
//  TipBook.swift
//  MESSAGE STYLE RULE: the big card (TipBook / CoachCard: icon, title, body, Got it / Next) = tutorials and instructions ONLY. Every message, notification, reward or status
//  (a streak, a rare colour, a purchase, a result) = the one-line banner (GameMessageCenter.post). Details: docs/UI_MESSAGES.md. Enforced by MessageStyleTests.
//
//  First-time tips: one show-once card per feature (the model; the card and its window are in TipCards.swift).
//  ONE queue and ONE flag family ("Jelbies.tip.<id>.v1", player-wide, written when the card APPEARS) next to the first-day tour (Start/FirstDayTour.swift);
//  a screen calls `request(id)` at its trigger and registers itself with `screenOpened(id)` / `screenClosed(id)`; `tick()` (a 0.25 s pump) offers the first queued card whose
//  screen is still open, 1.5 s after the last one went, and never while something else owns the game (`TipContext.blocked`).
//

import Foundation
import Observation
import SwiftUI

struct TipCard: Equatable {
    let id: String
    let symbol: String
    let title: String
    let body: String
}

/// What the game is doing right now; a card never shows (and a shown one hides) while any of it is true. Built by `TipBook.shared.context` (GameScreen), plain Bools so tests can set them.
struct TipContext: Equatable {
    var tour = false            // FirstDayTour.holdsGame
    var introHold = false       // GameCare.introHold
    var race = false            // a race is running (not the lobby)
    var show = false            // a Show performance
    var volley = false          // a match
    var raceWait = false
    var meal = false            // tray out, walking to it, eating
    var cutscene = false        // arrival, guest, park goodbye / walk-in, fades
    var focus = false           // the close-up
    var nightSkip = false
    var arranging = false       // decor arrange mode
    var walkthrough = false     // the home walkthrough (Tutorial) is up
    var settings = false        // Settings, Photo mode, a "?" sheet, any system sheet we know of
    /// Every card is held in the close-up (there is no close-up card).
    func blocked(for id: String) -> Bool { blocked }
    var blocked: Bool { tour || introHold || race || show || volley || raceWait || meal || cutscene || focus || nightSkip || arranging || settings }
}

@MainActor @Observable
final class TipBook {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let shared: TipBook = {
        let b = TipBook()
        NotificationCenter.default.addObserver(forName: StartFlow.didWipe, object: nil, queue: .main) { _ in MainActor.assumeIsolated { b.resetFlags() } }          // a wipe already took the flags (the whole defaults domain); this empties the queue too
        return b
    }()

    /// Seconds between a card going and the next one coming.
    static let gap: TimeInterval = 1.5

    nonisolated static func key(_ id: String) -> String { id == "show" ? "Jelbies.tip.show.v2" : "Jelbies.tip.\(id).v1" }          // (show: v2 12-04: the owner never saw the Jelly Show card; any stale v1 flag left on a device by an earlier build no longer hides it)
    /// ADDING AN ID HERE REQUIRES adding it to `MessageStyleTests.tutorialAllowList` with a note that it is an INSTRUCTION (teaches how to use something). A reward / notification / status is a banner, never a card here.
    nonisolated static let ids = ["feed", "clean", "tricks", "book", "dress", "play", "shop", "town", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"]
    nonisolated static var allKeys: [String] { ids.map { key($0) } }
    /// "Disable" on a tip / coach card, then Yes on "Disable Helpers?": no tip card and no coach card shows again (banners are not cards and are unaffected). "Show tips again" in Settings clears it.
    nonisolated static let disabledKey = "Jelbies.tips.disabled.v1"
    /// True once the player turned the helpers off. Read by the tip queue and by the race / volleyball / Show coach-card gates.
    var isDisabled: Bool { defaults.bool(forKey: Self.disabledKey) }
    /// Yes on "Disable Helpers?": the flag is written, the card up goes, the queue empties, and the first-day tour (if it is running) ends.
    func disableHelpers() {
        defaults.set(true, forKey: Self.disabledKey)
        queue.removeAll(); suspended = nil
        if current != nil { hide() }
        if FirstDayTour.shared.holdsGame { FirstDayTour.shared.skip() }
    }
    /// The coach cards that keep their flags beside the tips (Show coach + its old one-line tip, volleyball coach): "Show tips again" clears these too.
    nonisolated static var coachKeys: [String] { [ShowFlow.coachKey, ShowFlow.trickTutorialKey, key("volleycoach")] }

    /// The cards, word for word from the design (the Play card wording is the spec's spare line, "bump" made "bumps").
    static let cards: [TipCard] = [
        TipCard(id: "feed", symbol: "fork.knife", title: "Feeding", body: "Tap a food to put it on the tray. No food? Get some in the Shop."),
        TipCard(id: "clean", symbol: CareMenu.cleanSymbol, title: "Bath time", body: "Scrub, rinse, then polish to shine. Need a hand? Turn on Bath helper in Accessibility."),
        TipCard(id: "tricks", symbol: HUDMenu.symbol(.tricks), title: "Tricks", body: "Tap a trick and your Jelmiko does it. Locked ones are in the Shop."),
        TipCard(id: "book", symbol: "book.closed.fill", title: "Trick book", body: "Tap a trick to see it, or say its word. Add nicknames your Jelmiko will answer to."),
        TipCard(id: "dress", symbol: HUDMenu.symbol(.dress), title: "Dress up", body: "Tap Wear to put clothes on. Get more clothes in the Shop."),
        TipCard(id: "play", symbol: HUDMenu.symbol(.play), title: "Play", body: "Pick a toy. Flick a ball and they bump it back, or hold the bubble wand and they chase the bubbles."),
        TipCard(id: "shop", symbol: "bag.fill", title: "The Shop", body: "Spend JellyCoins on food, clothes and tricks. It all goes to your Bag."),
        TipCard(id: "town", symbol: "door.left.hand.open", title: "Where to?", body: "Race, dance and play to earn JellyCoins. Spend them in the Shop."),
        TipCard(id: "spring", symbol: "drop.fill", title: "The Jelly Spring", body: "Find a kind you love, then tap its button. Up to three can live at home."),
        TipCard(id: "park", symbol: "tree.fill", title: "The Park", body: "Tap a visitor to see their card. The more they play together, the closer friends they become."),
        TipCard(id: "trophies", symbol: "trophy.fill", title: "Trophies", body: "Win races, shows and volleyball matches. Every trophy is kept here."),
        TipCard(id: "race", symbol: "flag.checkered", title: "Jelly Race", body: RaceHelp.tip),
        TipCard(id: "show", symbol: HUDMenu.symbol(.tricks), title: "Jelly Show", body: "1. Dress in today\u{2019}s style. Matching clothes score most; a gold edge means a match.\n2. Pick a stage. Bigger stages pay more.\n3. Enter, tap L and R to the beat, then finish with a trick. The top 3 earn the most JellyCoins."),
        TipCard(id: "volley", symbol: UIImage(systemName: "figure.volleyball") != nil ? "figure.volleyball" : "sportscourt.fill", title: "Jelly Volleyball", body: "Tap as the ring closes to hit the ball. Tap ? to learn more."),
        TipCard(id: "camp", symbol: "tent.fill", title: "Jelmiko Camp", body: "When home is full, the others wait here. Tap one to bring them home."),
        TipCard(id: "powerup", symbol: "bolt.fill", title: "Power-up!", body: "Some foods give a boost for a while. The Shop shows which ones."),
        TipCard(id: "styles", symbol: "flask.fill", title: "Jelly Show styles", body: "Food fills these jars. Fuller jars in today's style score more in the Show."),
    ]
    static func card(_ id: String) -> TipCard? { cards.first { $0.id == id } }

    // MARK: state

    /// On screen now (its flag is already written).
    private(set) var current: String?
    /// The loading / welcome-back cover (or the launch curtain) is up: set by the game screen, read live. While it is, `current` stays as it is (nothing is dismissed, no flag changes) but `shown` is nil,
    /// so the window draws nothing and answers no touch; when the cover lifts the same card is drawn again in the same state.
    @ObservationIgnored var coverUp: () -> Bool = { false }
    /// What the window draws and answers for: the current card, never while a cover is up.
    var shown: String? { coverUp() || settling ? nil : current }
    private var settling: Bool { _ = settleTick; return now() < settleUntil }
    /// True for `coverFade` seconds after a cover lifts: the covers fade out (0.25 s welcome-back, 0.45 s launch curtain) and a card must not come back over the fading picture.
    private(set) var settleTick = 0
    @ObservationIgnored private var settleUntil = Date.distantPast
    nonisolated static let coverFade: TimeInterval = 0.6
    @ObservationIgnored private var lastCover = false
    private func trackCover() {
        let up = coverUp()
        if lastCover, !up {
            settleUntil = now().addingTimeInterval(Self.coverFade)
            Task { @MainActor [weak self] in try? await Task.sleep(nanoseconds: UInt64((Self.coverFade + 0.05) * 1_000_000_000)); self?.settleTick += 1 }          // (draws the card again once the fade is over)
        }
        lastCover = up
    }
    /// Waiting, first come first served.
    private(set) var queue: [String] = []
    /// The screens that are open right now.
    private(set) var open: Set<String> = []
    /// The card's frame in window points while it is drawn (the tap-outside check reads it).
    @ObservationIgnored var cardFrame: CGRect = .zero
    /// Landscape "Where to?": the island fills the screen, so the card covers map buttons whatever its place; there only "Got it" takes touches and the rest of the card lets them through to the map.
    @ObservationIgnored var passThrough = false
    @ObservationIgnored var gotItFrame: CGRect = .zero
    /// Screens that hold every card while they are up (Settings, a "?" sheet, Photo mode): `hold("settings", true)`.
    private(set) var holds: Set<String> = []
    func hold(_ k: String, _ on: Bool) { if on { holds.insert(k) } else { holds.remove(k) } }

    @ObservationIgnored var defaults: UserDefaults
    @ObservationIgnored var now: () -> Date = { Date() }
    @ObservationIgnored var context: () -> TipContext = { TipContext() }
    /// True on an iPhone turned to landscape: no card shows there (the map, the Bag's faces and the buttons leave no clear spot). Held cards wait in the queue; iPad is unchanged. Tests set this.
    @ObservationIgnored var landscapePhone: () -> Bool = { TipBook.deviceIsLandscapePhone }
    @MainActor static var deviceIsLandscapePhone: Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return false }
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow && !($0 is TipWindow) }
        guard let b = w?.bounds else { return false }
        return b.width > b.height
    }
    @ObservationIgnored private var lastEnd: Date?
    @ObservationIgnored private var lastLog = ""
    /// `-TipShow <id>` (dev only): that card ignores its flag and the gap (never the suppression).
    @ObservationIgnored private(set) var forced: String?
    @ObservationIgnored private var pump: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `-TipsReset 1` / `-TipShow <id>`: dev-only launch arguments (DevArgs.enabled; the store build strips them anyway).
    nonisolated static func launchOverrides(devArgs: Bool = DevArgs.enabled, defaults d: UserDefaults = .standard) -> (reset: Bool, show: String?) {
        guard devArgs else { return (false, nil) }
        let show = d.string(forKey: "TipShow")
        return (d.integer(forKey: "TipsReset") == 1, (show?.isEmpty ?? true) ? nil : show)
    }

    /// Applied once at launch (the app calls this when the room is built).
    func applyLaunchOverrides(devArgs: Bool = DevArgs.enabled, launch: UserDefaults = .standard) {
        let o = Self.launchOverrides(devArgs: devArgs, defaults: launch)
        if o.reset { resetFlags() }
        forced = o.show
    }

    // MARK: asking

    /// Seconds no tip card shows after the home walkthrough ends.
    nonisolated static let quietAfterTutorial: TimeInterval = 45
    @ObservationIgnored private var quietUntil = Date.distantPast
    /// No card for `seconds` from now (the tutorial just ended: cards are spaced out, never stacked on it).
    func quiet(for seconds: TimeInterval) { let until = now().addingTimeInterval(seconds); if until.timeIntervalSince(quietUntil) > 0 { quietUntil = until } }
    /// The tutorial taught this already: the card never shows (its flag is written).
    func markSeen(_ id: String) { defaults.set(true, forKey: Self.key(id)); queue.removeAll { $0 == id } }

    func isSeen(_ id: String) -> Bool { defaults.bool(forKey: Self.key(id)) }

    /// A screen's trigger. Ignored when the flag is set, the id is already queued / up, or `ready` is false (the Camp card waits for somebody to be there).
    func request(_ id: String, when ready: Bool = true) {
        guard ready, !isDisabled, Self.card(id) != nil else { return }
        guard forced == id || !isSeen(id) else { return }
        guard current != id, !queue.contains(id) else { return }
        queue.append(id)
        startPump()
    }

    func screenOpened(_ id: String) { open.insert(id) }
    func screenClosed(_ id: String) {
        open.remove(id)
        if current == id { drop() }
    }
    /// The card that was up when a cover went up (backgrounded / loading screen). Its flag is taken back AT ONCE (the app may be killed while away, and then the card is still unanswered); once the cover
    /// is down and the card's place is still the one up, the flag is written again and it shows as it was; if the place is not up it stays unwritten and shows on the next visit.
    @ObservationIgnored private var suspended: String?
    /// Called the moment a cover goes up (GameScreen) and by every tick.
    func noteCover() {
        trackCover()
        guard coverUp(), let c = current, suspended == nil else { return }
        suspended = c; defaults.removeObject(forKey: Self.key(c))
    }
    private func drop() {
        suspended = nil          // (a suspended card's flag is already gone: it stays gone, the card is simply unanswered)
        hide()
    }
    /// Got it, a tap outside, the screen going: the card goes; the next waits `gap`.
    func dismiss() {
        guard current != nil else { return }
        suspended = nil          // answered
        if let c = current { defaults.set(true, forKey: Self.key(c)) }
        consumeFrame = passThrough ? gotItFrame : cardFrame          // the tap that closed the card ends on the card: a touch that lands there a moment later is eaten by the window, never the control underneath
        consumeUntil = now().addingTimeInterval(Self.consumeGrace)
        hide()
    }
    /// Seconds after a dismissal during which the card's spot still swallows touches.
    nonisolated static let consumeGrace: TimeInterval = 0.5
    @ObservationIgnored var consumeFrame: CGRect = .zero
    @ObservationIgnored var consumeUntil: Date = .distantPast
    /// True when a touch at `p` (window points) must be swallowed by the tip window: on the card, or on the spot a card was just dismissed from.
    func swallows(_ p: CGPoint) -> Bool {
        if coverUp() || settling { return false }          // under a cover the card is not drawn: it takes no touch
        if current != nil { return (passThrough ? gotItFrame : cardFrame).insetBy(dx: -4, dy: -4).contains(p) }
        return now() < consumeUntil && consumeFrame.insetBy(dx: -4, dy: -4).contains(p)
    }
    private func hide() { current = nil; cardFrame = .zero; lastEnd = now() }

    /// Cards that belong to a screen the player opens (not to something that happens in the room): they show when that screen is first opened.
    nonisolated static let screenTips: Set<String> = ["book", "dress", "shop", "town", "spring", "trophies", "styles", "volley", "show", "race"]
    /// Index in the queue of a screen card whose screen is open now and that nothing else blocks (the home walkthrough also holds it).
    func screenTipReady(_ ctx: TipContext) -> Int? {
        guard !ctx.walkthrough else { return nil }
        return queue.firstIndex { Self.screenTips.contains($0) && open.contains($0) && !ctx.blocked(for: $0) }
    }

    /// The pump: shows the first queued card whose screen is open (flag written now), or hides the one up when the game becomes busy.
    func tick() {
        trackCover()
        if isDisabled, !queue.isEmpty || current != nil { queue.removeAll(); if current != nil { drop() } }
        let ctx = context()
        if let c = current {
            if coverUp() { noteCover(); return }          // under a cover: nothing changes (it comes back as it was, or is dropped below once the cover lifts and its place is not the one up)
            if ctx.blocked(for: c) || !holds.isEmpty || !open.contains(c) || landscapePhone() { drop() }
            else if suspended == c { defaults.set(true, forKey: Self.key(c)); suspended = nil }          // the cover lifted and the card's place is still up: it is back, answered-state as before          // (turned to landscape on an iPhone: gone, as if tapped outside; its flag was written on appear)
            return
        }
        if DevArgs.enabled, !queue.isEmpty { let line = "queue=\(queue) open=\(open.sorted()) ctx=\(ctx) holds=\(holds.sorted())"; if line != lastLog { lastLog = line; NSLog("[tips] %@", line) } }
        guard !queue.isEmpty, !coverUp(), holds.isEmpty, !landscapePhone() else { return }          // landscape iPhone: the queue holds, no flag is written
        var pick = screenTipReady(ctx)          // the first time a screen is opened its card comes at once: no gap, quiet time or bar message holds it (the player may close the screen again in seconds)
        if pick == nil {
            guard now().timeIntervalSince(quietUntil) >= 0 else { return }
            if let last = lastEnd, now().timeIntervalSince(last) < Self.gap, !(queue.first == forced && forced != nil) { return }
            if GameMessageCenter.shared.current != nil { return }          // one place: a tip card waits for the message on the bar (the bar waits for a tip too)
            pick = queue.firstIndex(where: { open.contains($0) && !ctx.blocked(for: $0) })
        }
        guard let i = pick else { return }
        let id = queue.remove(at: i)
        defaults.set(true, forKey: Self.key(id))          // written when the card APPEARS
        current = id
    }

    /// Settings > Show tips again: every tip flag goes, the queue empties. The first-day tour's flag stays.
    func resetFlags() {
        for k in Self.allKeys + Self.coachKeys + [Self.disabledKey] { defaults.removeObject(forKey: k) }
        queue.removeAll(); current = nil; cardFrame = .zero; lastEnd = nil
    }

    private func startPump() {
        guard pump == nil else { return }
        pump = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self else { return }
                PerfMeter.span("tipbook.tick") { self.tick() }
            }
        }
    }
}

extension TipContext {
    /// The live game's state. Not `tripActive`: the Park and the Camp ARE trips and have cards of their own; only their fades, walk-ins and goodbyes (any phase but playing) are cut-scenes.
    @MainActor static func live(_ c: GameCare) -> TipContext {
        TipContext(tour: FirstDayTour.shared.holdsGame, introHold: GameCare.introHold, race: c.race.active, show: c.show.active, volley: c.volley.active,
                   raceWait: c.raceWait != nil, meal: c.trayOut,
                   cutscene: (c.park.active && c.park.phase != .playing) || c.cafe.active || c.groom.active || c.guestBook.phase != .away || PhotoMode.shared.active,
                   focus: c.focus.isActive, nightSkip: c.nightSkip.active, arranging: c.arranging, walkthrough: Tutorial.shared.holdsGame, settings: false)
    }
}

extension View {
    /// While this view is up no tip card shows (Settings, a "?" sheet).
    func tipHold(_ key: String) -> some View {
        onAppear { TipBook.shared.hold(key, true) }.onDisappear { TipBook.shared.hold(key, false) }
    }
}
