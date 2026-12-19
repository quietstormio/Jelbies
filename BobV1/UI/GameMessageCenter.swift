//
//  GameMessageCenter.swift
//  THE MESSAGE STYLE: this slim one-line banner is for EVERY message, notification, reward and status (the streak, a rare colour, a purchase, a result). The big card (TipBook / CoachCard) is for tutorials and
//  instructions only. See docs/UI_MESSAGES.md; MessageStyleTests enforces it.
//  ONE place for every short on-screen message (voice lines, guest / park lines, refusals, toasts, sound captions): a single queue and a single bar.
//  The bar is the cream capsule at the top LEFT, at the HUD's left margin directly under the top-left control (the same pills the close-up's cuddle line always used), drawn in its own pass-through window (like the tip cards) so it
//  stands in the same spot over the room, the park, a Town screen or a sheet. Never over the left rail, the mic, the heart or a menu (they are at the bottom).
//  Behaviour: one message at a time (no overlap), 2.5 to 4 s by length, anything above chatty replaces a chatty line (a refusal / error too), repeats are merged, VoiceOver hears each once,
//  Reduce Motion gets a plain fade. Tip cards share the anchor (`GameMessageLayout`) and never show at the same time (the message waits for the tip). A sound caption is a second, smaller pill under the message; it never replaces a message and goes only when its time is up or the screen in front changes.
//  A page in front of the room (a Town page, the Shop, Settings, an album, the menu / the Spring) has a back button and a title in the top-left band, so the bar never stands there: a line said by a page stands in the page's free bottom band
//  (the tip cards' place), and a line that only makes sense in the room (the mic hint, what was heard, cuddle / rare notices ...) is held until the room is back. A line of the room is dropped when a page comes in front.
//  Thought bubbles above a Jelmiko (needs, the "Not hungry" label) are part of the world and stay where they are.
//

import SwiftUI
import UIKit
import Observation

/// Where the bar (and a tip card) stands: top LEFT, under the top-left control.
enum GameMessageLayout {
    /// Points below the top safe edge where the HUD's last top row ends (GameScreen measures it: the settings / coin row, plus the "Sleep until morning" pill when it is there).
    static var hudBottom: CGFloat = 60 { didSet { if oldValue != hudBottom { pokeBar() } } }
    static let defaultHudBottom: CGFloat = 60
    /// The park / camp (portrait) has a second row (the friends chips): its own value while it is up.
    static var hudBottomOverride: CGFloat?
    /// The bottom edge (window points) of the park's friends-chip row while it is on screen, measured by ParkChrome (a preference on the row itself), nil otherwise.
    /// The bar then stands 8 pt under it, whatever the width, however many chips, however the row lays out.
    nonisolated(unsafe) static var parkRowMaxY: CGFloat? { didSet { if oldValue != parkRowMaxY { pokeBar() } } }
    /// The bar re-reads its anchor when it changes (the park scene or the sleep pill can arrive after the message is up).
    static func pokeBar() { Task { @MainActor in GameMessageCenter.shared.layoutTick &+= 1 } }
    static func top(safeTop: CGFloat, portrait: Bool = true) -> CGFloat {
        if portrait, let y = parkRowMaxY { return y + 8 }
        return safeTop + (hudBottomOverride ?? hudBottom)
    }

    /// The HUD's left margin (GameScreen pads its rows 16 pt).
    static let margin: CGFloat = 16
    /// The bar's width: the screen less the margins (and the left safe inset), at most 520; on a phone on its side at most 55% so it stays clear of the right-hand corner.
    static func width(_ size: CGSize, safeLeft: CGFloat = 0, boost: CGFloat = 1) -> CGFloat {
        let landscape = size.width > size.height * 1.2
        let room = size.width - 2 * margin - safeLeft
        let cap = 520 * boost          // (a boosted voice line is drawn `boost` times bigger on iPad, so it gets that much more width; 1 = every other line)
        return landscape ? min(size.width * 0.55, cap, room) : min(room, cap)
    }
    /// iPad only: the heard / understood voice lines are drawn this much bigger than the other lines (owner: "make the text for iPad larger for commands"). 1 on iPhone and for every other line.
    static let voiceBoost: CGFloat = 1.5
    static func boost(for identifier: String?) -> CGFloat { HUDLayout.isPad && (identifier == "voice-heard" || identifier == "voice-understood") ? voiceBoost : 1 }
    static func left(safeLeft: CGFloat) -> CGFloat { safeLeft + margin }

    /// Where a line stands while a page is in front: the page's free bottom band, the same place its first-visit tip card uses (TipPlacement, Start/TipCards.swift): clear of the home indicator and of the page's pinned bottom bar.
    /// Returns the line's left x and its BOTTOM edge y (window points). Pure, so tests can run it for every size.
    /// The left edge is the page's own side margin (16 pt from the safe edge, the same left edge as the Shop's cards); the bottom is the tip card's.
    static func pageAnchor(page: String, size: CGSize, safe: UIEdgeInsets) -> CGPoint {
        var y = TipPlacement.origin(TipPlace.of(page), size: size, safe: safe, heads: [], h: 0)?.y ?? size.height - safe.bottom - 12
        let lift = TipPlace.of(page).offset          // the page's pinned bar stands below this line, sideways too (the tip card ignores it there: it stands on the other side)
        if lift > 0 { y = min(y, size.height - lift) }
        return CGPoint(x: left(safeLeft: safe.left), y: y)
    }
    static func pageWidth(_ size: CGSize, safeLeft: CGFloat = 0) -> CGFloat { width(size, safeLeft: safeLeft) }
}

@MainActor
@Observable
final class GameMessageCenter {
    static let shared = GameMessageCenter()
    /// Counts every posted line (the dev stuck detector's "a tap was answered", Dev/StuckDetector.swift). Not observed.
    @ObservationIgnored var stuckSerial = 0

    /// Higher replaces lower. `caption` = a sound caption (never queues), `chatty` = what was heard / a visitor's small talk, `normal` = most lines, `important` = a refusal or error.
    enum Priority: Int, Comparable, Sendable {
        case caption, chatty, normal, important
        static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
    }
    /// `outing`: gone as soon as the park / camp outing is over (a line said out there must not turn up back at home).
    enum Scope: Sendable { case none, outing }

    struct Message: Identifiable, Equatable {
        let id: Int
        let text: String
        let icon: String?
        let priority: Priority
        let scope: Scope
        let identifier: String
        let announce: Bool
        var posted: Date
        /// The screen it belongs to: the page in front when it was said (nil = the room / a scene; a room-only line is always nil, even when it was said under a page).
        var page: String? = nil
        /// A hint that stays until the player acts (VoiceOver / "Longer hints"): up to `stickyMax`, or until `dismiss(identifier:)`.
        var sticky = false
        /// A reward line that must be readable: stays at least this long (nil = the usual 2.5-4 s by length).
        var life: TimeInterval? = nil
        var shownAt: Date?
        var duration: TimeInterval { sticky ? GameMessageCenter.stickyMax : max(GameMessageCenter.duration(for: text), life ?? 0) }
    }

    static let minDuration: TimeInterval = 2.5, maxDuration: TimeInterval = 4.0
    static let mergeWindow: TimeInterval = 4          // the same line again within this long of its last showing is dropped
    static let staleAfter: TimeInterval = 8           // a queued line that waited this long (a tip held the bar) is dropped
    static let queueCap = 4
    static let stickyMax: TimeInterval = 60
    /// Hints stay until used when VoiceOver is on or "Longer hints" is set (Settings: "Hints stay until you use them").
    static var hintsSticky: Bool { A11ySettings.shared.longerHints || UIAccessibility.isVoiceOverRunning }

    /// 2.5 s up to 20 characters, 4 s from 60, linear between.
    nonisolated static func duration(for text: String) -> TimeInterval {
        let n = Double(text.count)
        let f = min(1, max(0, (n - 20) / 40))
        return minDuration + (maxDuration - minDuration) * f
    }

    /// Lines that only make sense in the room: under a page they are held (shown when the room is back, or dropped as stale), and a shown one is dropped when a page comes in front.
    nonisolated static let roomOnly: Set<String> = ["voice-tip", "voice-heard", "voice-understood", "cuddle-notice", "best-hug-reveal", "best-hug-locked", "camp-note", "welcome-home", "rare-spring-notice", "streak-day", "play-hint", "play-net-none", "guest-coming", "guest-note"]
    /// Room lines that are never dropped for waiting (a tip card that holds the bar when the room is back must not eat them): a bought Jelmiko's "<name> is at Jelmiko Camp" is the only word the player gets that it is there.
    nonisolated static let neverStale: Set<String> = ["camp-note"]
    /// Lines of the Shop that wait while its item sheet is up (the sheet covers the bottom band).
    nonisolated static let heldWhileSheet: Set<String> = ["shop-bought-toast", "shop-wear-toast"]

    /// The first-day tour's intro card has taken the top HUD row's place: the bar is not drawn then. A line on the bar goes back to waiting; every waiting line starts its wait again when the row is back.
    var tourHold = false { didSet { if oldValue != tourHold { applyTourHold() } } }
    private func applyTourHold() {
        let now = clock()
        if tourHold {
            if let c = current { var r = c; r.shownAt = nil; r.posted = now; queue.insert(r, at: 0); current = nil }
            caption = nil
        } else {
            for i in queue.indices { queue[i].posted = now }
        }
        layoutTick &+= 1
        tick(now: now)
    }
    /// The screen in front, as GameScreen sees it (nil = the room): "town", "shop", "race", "show", "volley", "profile", "friends", "settings", "album" (ids as the tip cards' `TipPlace.of`).
    var gamePage: String? { didSet { if oldValue != gamePage { recomputePage() } } }
    /// The menu / the Jelly Spring / the opening replace the game (ContentView).
    var menuUp = false { didSet { if oldValue != menuUp { recomputePage() } } }
    /// Texts the page in front already shows in its own reserved place (a lobby's "why" line): a refusal with the same text is not drawn a second time. Keyed by the line's identifier.
    @ObservationIgnored var pageShows: [String: String] = [:]
    /// The Shop's item sheet is up.
    var sheetUp = false { didSet { if oldValue != sheetUp { tick(now: clock()) } } }
    /// What is in front now: nil = the room or a scene (the bar is where it always was), else a page (the bar stands in its bottom band).
    private(set) var page: String?
    private func recomputePage() {
        let now = clock()
        let new = menuUp ? "menu" : gamePage
        guard new != page else { return }
        page = new
        // a line said on another screen goes: shown lines of the old screen, queued lines that are not held for the room (a refusal always stays: it must be seen)
        func goes(_ m: Message) -> Bool { m.page != new && !(m.priority == .important && !Self.roomOnly.contains(m.identifier)) }
        if let c = current, goes(c) {
            current = nil
            // the one-time mic hint that was on the bar for less than its time when a page opened (the hint's "seen" flag is already set, and its task never posts again): it goes back to waiting for the room
            if c.identifier == "voice-tip" || c.identifier == "guest-note", new != nil, let s = c.shownAt, now.timeIntervalSince(s) < c.duration { var r = c; r.shownAt = nil; queue.insert(r, at: 0) }
        }
        if let c = caption, goes(c) { caption = nil }
        queue.removeAll { goes($0) && !Self.roomOnly.contains($0.identifier) }
        for i in queue.indices where Self.roomOnly.contains(queue[i].identifier) { queue[i].posted = now }          // (a held room line starts its wait again when the screen changes: back in the room it shows, then the normal timing applies)
        pruneHooks()
        layoutTick &+= 1
        tick(now: now)
    }
    /// A held line (a room line under a page, a Shop toast under its sheet) is not shown yet.
    private func canShow(_ m: Message) -> Bool {
        if tourHold { return false }
        if page != nil, Self.roomOnly.contains(m.identifier) { return false }
        if sheetUp, Self.heldWhileSheet.contains(m.identifier) { return false }
        return true
    }

    /// Bumped when the bar's anchor moves (GameMessageLayout); the bar reads it so it re-places itself.
    var layoutTick = 0
    private(set) var current: Message?
    /// The sound caption: its own small pill under the message (or alone in the bar's place). At most one; a newer caption replaces it, it never replaces or waits for a message.
    private(set) var caption: Message?
    private(set) var queue: [Message] = []
    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var lastShown: (text: String, at: Date)?
    /// The time the screen-change paths use (tests swap it).
    @ObservationIgnored var clock: () -> Date = { Date() }
    /// A tip card is up: the bar waits (tests swap it).
    @ObservationIgnored var tipShowing: () -> Bool = { TipBook.shared.current != nil }
    /// Real use schedules the expiry itself; tests turn it off and call `tick(now:)`.
    @ObservationIgnored var autoSchedule = true
    @ObservationIgnored private var timer: Task<Void, Never>?

    nonisolated deinit {}

    func post(_ text: String, icon: String? = nil, priority: Priority = .normal, scope: Scope = .none, identifier: String = "game-message", announce: Bool = true, sticky: Bool = false, life: TimeInterval? = nil, onShown: (() -> Void)? = nil, now: Date = Date()) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stuckSerial &+= 1          // (no-stuck-r1: the dev stuck detector reads "the game said something")
        tick(now: now)
        if priority == .caption {
            if caption?.text == text { return }
            seq += 1
            caption = Message(id: seq, text: text, icon: icon, priority: .caption, scope: scope, identifier: identifier, announce: false, posted: now, page: page, shownAt: now)
            arm(now: now)
            return
        }
        if current?.text == text || queue.contains(where: { $0.text == text }) { return }          // a repeat: merged
        if let l = lastShown, l.text == text, now.timeIntervalSince(l.at) < Self.mergeWindow { return }
        seq += 1
        let m = Message(id: seq, text: text, icon: icon, priority: priority, scope: scope, identifier: identifier, announce: announce, posted: now, page: Self.roomOnly.contains(identifier) ? nil : page, sticky: sticky, life: life, shownAt: nil)
        if let onShown { hooks[m.id] = onShown }
        if canShow(m) {
            if let c = current, Self.replaces(m, c) { show(m, now: now); return }
            if current == nil, !tipShowing() { show(m, now: now); return }
        }
        queue.append(m)
        queue = Self.stableSorted(queue)          // (highest first, equal priorities in the order posted)
        if queue.count > Self.queueCap { queue.removeLast(queue.count - Self.queueCap) }
        pruneHooks()
        arm(now: now)
    }
    /// `onShown` callbacks of lines still waiting (a line that was dropped never calls its own: a hint is only "seen" once it was on the bar).
    @ObservationIgnored private var hooks: [Int: () -> Void] = [:]
    private func pruneHooks() { let waiting = Set(queue.map(\.id)); hooks = hooks.filter { waiting.contains($0.key) } }

    nonisolated static func replaces(_ new: Message, _ cur: Message) -> Bool {
        return cur.priority == .chatty && new.priority >= .normal
    }
    private nonisolated static func stableSorted(_ q: [Message]) -> [Message] { q.enumerated().sorted { a, b in a.element.priority != b.element.priority ? a.element.priority > b.element.priority : a.offset < b.offset }.map(\.element) }

    /// Expire the current line, drop stale queued ones, promote the next (unless a tip card is up).
    func tick(now: Date = Date()) {
        if let c = current, let s = c.shownAt, now.timeIntervalSince(s) >= c.duration { current = nil }
        if let c = caption, let s = c.shownAt, now.timeIntervalSince(s) >= c.duration { caption = nil }
        queue.removeAll { !tourHold && now.timeIntervalSince($0.posted) > Self.staleAfter && !(page != nil && Self.roomOnly.contains($0.identifier)) && !Self.neverStale.contains($0.identifier) }          // (a room-only line held under a page waits for the room: it does not go stale there)
        if current == nil, !tipShowing(), let i = queue.firstIndex(where: { canShow($0) }) { show(queue.remove(at: i), now: now) }
        pruneHooks()
        if current != nil || caption != nil || !queue.isEmpty { arm(now: now) }
    }

    /// THE RULE: a refused start never returns silently. Every place that says "not now" (a blocker, a closed door, a greyed button) calls this with the reason, so the player always hears why and what to do.
    /// An empty reason still says something kind (`fallback`).
    static let fallback = "Not right now. Try again in a moment."
    func refuse(_ why: String?, now: Date = Date()) {
        if let t = why, !t.isEmpty, pageShows.values.contains(t) { stuckSerial &+= 1; return }          // the page already says it in its own reserved line: the player sees it, no second copy on the bar
        post((why?.isEmpty == false ? why! : Self.fallback), priority: .important, identifier: "refusal", now: now)
    }

    /// Drop everything said under `scope` (the outing ended).
    func dismiss(scope: Scope, now: Date = Date()) {
        guard scope != .none else { return }
        queue.removeAll { $0.scope == scope }
        pruneHooks()
        if current?.scope == scope { current = nil; tick(now: now) }
    }
    /// The player acted: a sticky hint (or any line) with this identifier goes now.
    func dismiss(identifier: String, now: Date = Date()) {
        queue.removeAll { $0.identifier == identifier }
        pruneHooks()
        if current?.identifier == identifier { current = nil; tick(now: now) }
    }
    func clear() { current = nil; caption = nil; queue = []; hooks = [:]; lastShown = nil; timer?.cancel() }

    private func show(_ m: Message, now: Date) {
        var m = m; m.shownAt = now
        current = m
        lastShown = (m.text, now)
        hooks.removeValue(forKey: m.id)?()          // actually on the bar now
        if m.announce { A11yAnnounce.say(m.text, priority: m.priority == .important ? .high : .normal, now: now) }          // VoiceOver: once, when it appears
        arm(now: now)
    }

    private func arm(now: Date) {
        guard autoSchedule else { return }
        timer?.cancel()
        var wait: TimeInterval = 0.5
        let live = [current, caption].compactMap { $0 }.compactMap { m in m.shownAt.map { m.duration - now.timeIntervalSince($0) } }
        if let soon = live.min() { wait = max(0.05, soon + 0.02) }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.tick()
        }
    }
}

// MARK: the bar

struct GameMessageBar: View {
    let center: GameMessageCenter
    private let book = TipBook.shared
    static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled || A11ySettings.shared.reduceMotion }

    var body: some View {
        GeometryReader { geo in
            let safe = GameMessageHost.safeInsets
            let _ = center.layoutTick
            let w = GameMessageLayout.width(geo.size, safeLeft: safe.left, boost: GameMessageLayout.boost(for: center.current?.identifier))
            // a caption sits under the message, or under a top tip card (a caption is never dropped for a tip); alone it takes the bar's place
            let tipBottom: CGFloat? = book.current != nil && book.cardFrame.minY < geo.size.height / 2 && book.cardFrame != .zero ? book.cardFrame.maxY + 6 : nil
            let top = GameMessageLayout.top(safeTop: safe.top, portrait: geo.size.height > geo.size.width)
            if let page = center.page {
                // a page is in front: its header (back button, title) owns the top band, so the line stands in the page's free bottom band, where its tip card stands
                let o = GameMessageLayout.pageAnchor(page: page, size: geo.size, safe: safe)
                ZStack(alignment: .bottomLeading) {
                    Color.clear
                    VStack(alignment: .leading, spacing: 6) {
                        if let c = center.caption {
                            GameMessageCapsule(text: c.text, icon: c.icon, identifier: c.identifier, small: true).id(c.id).transition(.opacity)
                        }
                        if let m = center.current {
                            GameMessageCapsule(text: m.text, icon: m.icon, identifier: m.identifier).id(m.id)
                                .transition(Self.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 10)))
                        }
                    }
                    .frame(maxWidth: GameMessageLayout.pageWidth(geo.size, safeLeft: safe.left), alignment: .leading)
                    .padding(.leading, o.x)
                    .padding(.bottom, max(0, geo.size.height - o.y))
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
                .animation(.easeOut(duration: 0.25), value: center.current?.id)
                .animation(.easeOut(duration: 0.2), value: center.caption?.id)
            } else {
            ZStack(alignment: .topLeading) {
                Color.clear
                VStack(alignment: .leading, spacing: 6) {
                    if let m = center.current {
                        GameMessageCapsule(text: m.text, icon: m.icon, identifier: m.identifier)
                            .id(m.id)
                            .transition(Self.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -10)))
                    }
                    if tipBottom == nil, let c = center.caption {
                        GameMessageCapsule(text: c.text, icon: c.icon, identifier: c.identifier, small: true)
                            .id(c.id)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: w, alignment: .leading)
                .padding(.leading, GameMessageLayout.left(safeLeft: safe.left))
                .padding(.top, top)
                if let y = tipBottom, let c = center.caption {
                    GameMessageCapsule(text: c.text, icon: c.icon, identifier: c.identifier, small: true)
                        .id(c.id)
                        .frame(maxWidth: w, alignment: .leading)
                        .padding(.leading, GameMessageLayout.left(safeLeft: safe.left))
                        .padding(.top, y)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .animation(.easeOut(duration: 0.25), value: center.current?.id)
            .animation(.easeOut(duration: 0.2), value: center.caption?.id)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// The message line: the card's own radius rule (24 pt continuous: a capsule when it is one line), padding (16 sides), type (body 15 bold, caption 14 bold for the small sound caption), fill, ink and shadow
/// (Tutorial/CoachTokens.swift). Never clipped: a long line wraps and the pill grows. Also what the tests and the boards look at.
struct GameMessageCapsule: View {
    let text: String
    var icon: String? = nil
    var identifier = "game-message"
    /// The sound caption's size: a smaller pill, same look.
    var small = false
    /// iPad: the pill is laid out at its phone design size and drawn `HUDLayout.padScale` bigger (the top pills' scale: text, icon, padding and corner radius together, so it reads at the same size as the HUD). 1 on iPhone.
    static var padScale: CGFloat { HUDLayout.padScale(size: HUDLayout.padWindowSize) }

    var body: some View { PadScaled(scale: Self.padScale * GameMessageLayout.boost(for: identifier)) { pill } }

    private var pill: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).font(.system(size: small ? 12 : 16, weight: .bold)).foregroundStyle(Coach.accent).accessibilityHidden(true) }
            Text(text)
                .font(small ? Coach.caption() : Coach.body())
                .foregroundStyle(Coach.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, small ? 12 : Coach.inset).padding(.vertical, small ? 6 : 10)
        .background(RoundedRectangle(cornerRadius: Coach.cardRadius, style: .continuous).fill(Coach.fill).shadow(color: Coach.shadow, radius: small ? 5 : 10, y: small ? 2 : 4))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: the window

/// A clear window the bar lives in: above the room, the Town screens and sheets, and it never takes a touch.
final class GameMessageWindow: UIWindow {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

@MainActor
enum GameMessageHost {
    private static var window: GameMessageWindow?
    static var safeInsets: UIEdgeInsets { TipWindowHost.safeInsets }

    static func install() {
        guard window == nil else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = GameMessageWindow(windowScene: scene)
        w.windowLevel = .normal + 4
        w.backgroundColor = .clear
        let host = UIHostingController(rootView: GameMessageBar(center: .shared))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = false
        window = w
    }
}
