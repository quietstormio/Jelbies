//
//  Tutorial.swift
//  The tutorial engine's model (no views): the step list, what each step waits for, progress that survives a kill, Skip, and the first-hungry reminder.
//  The overlay is TutorialOverlay.swift (its own top window); the card is CoachCard.swift. A step waits for the REAL action: `tick(world:)` reads a plain `TutorialWorld`
//  snapshot (what is open, what is on screen) and moves on when the step's wait is true. The game's own code is never changed by the tutorial: it only looks.
//  Phase A content: the intro, Cuddle, the care heart, Go out; plus the first-hungry reminder (heart > Feed > food). Later phases add their chapters to `homeSteps`.
//

import Foundation
import Observation
import SwiftUI

/// What the game looks like right now, as far as the tutorial cares. Plain values so tests can build one.
struct TutorialWorld: Equatable {
    var menuOpen = false          // the care menu (heart) is open
    var townOpen = false          // the Go out screens
    var focusActive = false       // the cuddle close-up
    var focusLeaving = false      // "Let them go" was pressed: the camera is still easing out (the step is already done: the next card must not wait for the glide)
    var hearts = false            // hearts are floating (a rub works)
    var hungry = false            // the Jelmiko wants food (the food bubble is due)
    var trayOut = false           // a meal is on
    var busy = false              // something else owns the game: a race, a show, a trip, a cut-scene...
    var sheetOpen = false         // Settings, Photo mode or a "?" sheet is up
    var targets: Set<String> = []          // controls on screen that registered a frame
}

enum TutorialWait: Equatable {
    case button               // a button on the card
    case arrival              // the run-in is over
    case menuOpen, menuClosed, townOpen, focusOpen, focusClosed, hearts, trayOut
    case target(String)
    case anyTarget([String])
}

struct TutorialStep: Equatable {
    enum Kind: Equatable { case arrival, intro, spot, card }
    enum Place: Equatable { case top, low }
    /// What a missing control does after a few seconds: move on, or go back to the step that shows it.
    enum Missing: Equatable { case advance, back(String) }
    let id: String
    let chapter: Int
    var kind: Kind
    var title: String? = nil
    var text: String? = nil
    var button: String? = nil
    var target: String? = nil
    var shape: CoachShape = .capsule
    var place: Place = .top
    /// The card stands at `place` (top / low) instead of beside its ring: used where the ring's neighbours are what the card would cover (the menu's rows).
    var pinned = false
    /// The card prefers the side of its ring: the control sits in the left rail with empty floor beside it.
    var beside = false
    var wait: TutorialWait
    var missing: Missing = .advance
    /// "Tap {name}." and friends: {name} is the Jelmiko's name.
    func line(_ name: String) -> String? { text?.replacingOccurrences(of: "{name}", with: name) }
    func head(_ name: String) -> String? { title?.replacingOccurrences(of: "{name}", with: name) }
}

@MainActor @Observable
final class Tutorial {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let shared = Tutorial()

    nonisolated static let stateKey = "Jelbies.tutorial.state.v1"          // "progress" | "done" | "skipped"
    nonisolated static let chapterKey = "Jelbies.tutorial.chapter.v1"      // the furthest chapter reached (resume goes to its start)
    nonisolated static let hungryKey = "Jelbies.tutorial.hungry.v1"        // the first-hungry reminder was shown
    nonisolated static var allKeys: [String] { [stateKey, chapterKey, hungryKey] }

    /// The chapters shown as dots (Phase A: Cuddle, Care, Go out).
    static let chapterTitles = ["Cuddle", "Care", "Go out"]
    static var chapterCount: Int { chapterTitles.count }

    // MARK: the content

    /// The home walkthrough. Chapter 0 is the intro; chapters 1... are the dots.
    static let homeSteps: [TutorialStep] = [
        TutorialStep(id: "arrive", chapter: 0, kind: .arrival, wait: .arrival),
        TutorialStep(id: "intro", chapter: 0, kind: .intro, title: "This is your Jelmiko, {name}.", text: "To take care of them, you can:", button: "Show me how", target: "jelmiko", wait: .button),
        // 1 Cuddle
        TutorialStep(id: "cuddle.tap", chapter: 1, kind: .spot, title: "Double tap {name} to pick them.", target: "jelmiko", wait: .target("come")),
        TutorialStep(id: "cuddle.come", chapter: 1, kind: .spot, title: "Tap Come here for a cuddle.", target: "come", pinned: true, wait: .focusOpen, missing: .back("cuddle.tap")),
        TutorialStep(id: "cuddle.rub", chapter: 1, kind: .card, title: "Rub {name}'s head.", text: "Cuddles make them happy.", place: .low, wait: .hearts),
        TutorialStep(id: "cuddle.release", chapter: 1, kind: .spot, title: "Tap Let {name} go.", text: "Do it when you're done.", target: "release", wait: .focusClosed),
        // 2 Care menu
        TutorialStep(id: "care.heart", chapter: 2, kind: .spot, title: "Tap the heart.", text: "It opens {name}'s care menu.", target: "care", wait: .menuOpen),
        TutorialStep(id: "care.menu", chapter: 2, kind: .spot, title: "Care, dress-up and more are in here.", text: "Tap the heart to close it.", target: "care", pinned: true, wait: .menuClosed),
        // 3 Go out
        TutorialStep(id: "out.go", chapter: 3, kind: .spot, title: "Tap Go out.", text: "Visit the town.", target: "goout", beside: true, wait: .townOpen),
        TutorialStep(id: "out.town", chapter: 3, kind: .card, title: "Games earn you JellyCoins.", text: "Race, dance and play. Spend them in the Shop.", button: "Got it", place: .top, wait: .button),
        // the Go out screens close here: the walkthrough ends in the room
        TutorialStep(id: "bag.show", chapter: 3, kind: .spot, title: "This is your Bag.", text: "Your food, clothes and toys are inside.", button: "Next", target: "bag", wait: .button, missing: .advance),
        TutorialStep(id: "finale", chapter: 3, kind: .card, title: "Your journey starts now!", text: "{name} is so happy you're here. Take care of each other, play together, and earn JellyCoins in games along the way.", button: "Let's go!", place: .top, wait: .button),
    ]

    /// The first-hungry reminder: heart, Feed, then the food (or, with an empty bag, the way to the Shop).
    static let hungrySteps: [TutorialStep] = [
        TutorialStep(id: "hungry.heart", chapter: 1, kind: .spot, title: "{name} is hungry!", text: "Tap the heart to feed them.", target: "care", wait: .menuOpen),
        TutorialStep(id: "hungry.feed", chapter: 1, kind: .spot, title: "Tap Feed.", target: "feed", wait: .anyTarget(["food", "feed-empty"]), missing: .back("hungry.heart")),
    ]
    static let hungryFood = TutorialStep(id: "hungry.food", chapter: 1, kind: .spot, title: "Tap a food.", text: "It goes on the tray.", target: "food", shape: .rounded(16), wait: .trayOut, missing: .advance)
    static let hungryNoFood = TutorialStep(id: "hungry.nofood", chapter: 1, kind: .spot, title: "No food yet!", text: "Tap Go out to visit the Shop.", target: "goout", wait: .townOpen)

    /// Every line a player reads (the text rules apply to all of them).
    static var allLines: [String] {
        (homeSteps + hungrySteps + [hungryFood, hungryNoFood]).flatMap { [$0.title, $0.text, $0.button].compactMap { $0 } } + introRows.map(\.text)
    }

    static let introRows: [CoachRow] = [
        CoachRow(symbol: "fork.knife", color: 0xF29B4B, text: "Feed them."),
        CoachRow(symbol: "drop.fill", color: 0x4BA8E8, text: "Give water."),
        CoachRow(symbol: "heart.fill", color: 0xA8405F, text: "Cuddle them."),
        CoachRow(symbol: "soccerball", color: 0x5DBB6A, text: "Play with toys."),
        CoachRow(symbol: "moon.zzz.fill", color: 0x8E7CE0, text: "Let them sleep."),
        CoachRow(symbol: "coin", color: 0xE8B83A, text: "Earn JellyCoins in games."),
    ]

    // MARK: state

    private(set) var steps: [TutorialStep] = []
    private(set) var index = 0
    private(set) var active = false
    /// The first-hungry reminder is up (it does not freeze the needs).
    private(set) var isHint = false
    var name = ""
    private(set) var replay = false
    /// An iPhone held sideways, the intro card is up: the top HUD row / the heart are not drawn (the card takes the row's place / reaches the heart). Set by the overlay.
    private(set) var introHidesTopRow = false
    private(set) var introCoversHeart = false
    func setIntroHides(row: Bool, heart: Bool) { if introHidesTopRow != row { introHidesTopRow = row }; if introCoversHeart != heart { introCoversHeart = heart } }
    /// Bumped on every step (the overlay refocuses VoiceOver on it).
    private(set) var serial = 0
    private(set) var world = TutorialWorld()
    /// Frames the card sits on, set by the overlay (window points); the window's hit test reads it.
    @ObservationIgnored var cardFrame: CGRect = .zero
    @ObservationIgnored var defaults: UserDefaults = .standard
    @ObservationIgnored var now: () -> Date = { Date() }
    @ObservationIgnored private var stepStart = Date.distantPast
    @ObservationIgnored private var missingSince: Date?
    /// The care menu was seen open during this step ("close it" only counts after it was open).
    @ObservationIgnored private var sawMenuOpen = false
    /// ... and closed ("open it" only counts after the player was seen with it closed: a new cuddle leaves the menu open).
    @ObservationIgnored private var sawMenuClosed = false
    @ObservationIgnored private var lastBeat = 0
    /// Seconds a step stays before the next one may take over (a card never flashes past), and how long a missing control is waited for.
    static let minDwell: TimeInterval = 0.4
    /// How often the walkthrough looks at the world (the next card follows an action within this plus nothing else, once `minDwell` has passed).
    static let tickInterval: TimeInterval = 0.1
    static let missingWait: TimeInterval = 6
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored var worldProvider: (() -> TutorialWorld)?
    @ObservationIgnored var onChange: (() -> Void)?
    /// A cover hides the room (cold-launch curtain, welcome-back cover): set by the game screen; read live by the window so it never draws over a cover.
    @ObservationIgnored var coverUp: () -> Bool = { false }
    @ObservationIgnored private var wasPaused = false
    /// The step's action was seen NOT done at some look since it appeared (so the player did it, rather than it being done already when the card came up).
    @ObservationIgnored private var sawUnsatisfied = false
    /// The last card is up: the room throws its confetti (set by the game screen).
    @ObservationIgnored var onFinale: (() -> Void)?

    var step: TutorialStep? { active && steps.indices.contains(index) ? steps[index] : nil }
    /// The step is waiting out of sight: another screen has the game (a race, a show, the Park, Settings) or the Go out screens are up while the step is about the home room.
    var paused: Bool {
        guard let s = step else { return false }
        if coverUp() { return true }          // the loading / welcome-back cover (or any other full-screen cover) is up: nothing of the tutorial shows or moves over it
        guard s.kind != .arrival else { return false }
        if world.busy || world.sheetOpen { return true }
        if world.townOpen, s.wait != .townOpen, s.id != "out.town" { return true }
        return false
    }
    /// What the window draws and answers touches for.
    var shownStep: TutorialStep? { paused ? nil : step }
    var holdsGame: Bool { active }
    /// The game's needs and bubbles wait while the home walkthrough runs (not for the hungry reminder).
    var freezesNeeds: Bool { active && !isHint }
    var chapterCount: Int { Self.chapterCount }

    var isDone: Bool { defaults.string(forKey: Self.stateKey) == "done" }
    var wasSkipped: Bool { defaults.string(forKey: Self.stateKey) == "skipped" }
    var inProgress: Bool { defaults.string(forKey: Self.stateKey) == "progress" }
    var furthestChapter: Int { defaults.integer(forKey: Self.chapterKey) }

    // MARK: starting

    /// Index of the first step of a chapter.
    static func chapterStart(_ chapter: Int, in steps: [TutorialStep] = homeSteps) -> Int {
        steps.firstIndex { $0.chapter == chapter && $0.kind != .arrival } ?? 0
    }

    /// A new game's first day (`run`: the Jelmiko runs in first), or a replay (Settings): the whole walkthrough from the intro.
    func begin(name: String, replay: Bool, run: Bool) {
        self.name = name; self.replay = replay
        steps = run ? Self.homeSteps : Self.homeSteps.filter { $0.kind != .arrival }
        isHint = false
        if !replay { defaults.set("progress", forKey: Self.stateKey); defaults.set(0, forKey: Self.chapterKey) }
        go(to: 0)
        active = true
        startLoop()
        sync()
    }

    /// The app was killed mid-tutorial: back to the start of the chapter it had reached. Returns whether it resumed.
    @discardableResult
    func resumeIfNeeded(name: String) -> Bool {
        guard !active, inProgress else { return false }
        self.name = name; replay = false; isHint = false
        steps = Self.homeSteps.filter { $0.kind != .arrival }
        go(to: Self.chapterStart(furthestChapter, in: steps))
        active = true
        startLoop()
        sync()
        return true
    }

    /// The run-in is over.
    func arrivalDone() {
        guard step?.kind == .arrival else { return }
        advance()
    }

    // MARK: moving

    private func go(to i: Int) {
        index = i; serial += 1; stepStart = now(); missingSince = nil; sawMenuOpen = false; sawMenuClosed = false; sawUnsatisfied = false
        if DevArgs.enabled { NSLog("[tut] -> %@", steps.indices.contains(i) ? steps[i].id : "-") }
        if step?.id == "finale" { onFinale?() }          // confetti over the room, then the Get started card
        if step?.id == "out.town", !replay { TipBook.shared.markSeen("town") }          // this card already says what the "Where to?" tip says
        if let s = step, !replay, !isHint, s.chapter > furthestChapter { defaults.set(s.chapter, forKey: Self.chapterKey) }
    }

    private func advance() {
        if step?.id == "out.town" { TutorialSignals.shared.closeTown += 1 }          // the walkthrough never ends on the Go out screens: back to the room
        if index + 1 < steps.count { go(to: index + 1) } else { finish(completed: true) }
    }

    /// The button on a card.
    func buttonTapped() {
        guard let s = step, s.wait == .button else { return }
        advance()
    }

    func skip() { finish(completed: false) }

    /// Ends it. A finished or skipped home walkthrough is done for good (a replay writes nothing).
    func finish(completed: Bool) {
        guard active else { return }
        if DevArgs.enabled { NSLog("[tut] finish completed=%d hint=%d at %@", completed ? 1 : 0, isHint ? 1 : 0, step?.id ?? "-") }
        let hint = isHint
        active = false; isHint = false; loop?.cancel(); loop = nil; cardFrame = .zero
        TipBook.shared.quiet(for: hint ? 20 : TipBook.quietAfterTutorial)          // tip cards do not pop right after a walkthrough
        if hint { defaults.set(true, forKey: Self.hungryKey) }
        else if !replay {
            defaults.set(completed ? "done" : "skipped", forKey: Self.stateKey)
            defaults.set(true, forKey: FirstDayTour.doneKey)
        }
        sync()
    }

    /// Back to nothing (start over, back to the menu): never leaves the game held.
    func reset() { active = false; isHint = false; steps = []; index = 0; loop?.cancel(); loop = nil; cardFrame = .zero; sync() }

    /// Settings > Replay tutorial: every flag stays; the walkthrough plays again from the intro.
    func replayFromSettings(name: String) { begin(name: name, replay: true, run: false) }

    /// Capture aid (`-TutorialStep <id>`): start on that step.
    func jump(toID id: String) { if let i = steps.firstIndex(where: { $0.id == id }) { go(to: i) } }

    // MARK: waiting

    static func satisfied(_ w: TutorialWait, _ world: TutorialWorld) -> Bool {
        switch w {
        case .button, .arrival: return false
        case .menuOpen: return world.menuOpen
        case .menuClosed: return !world.menuOpen
        case .townOpen: return world.townOpen
        case .focusOpen: return world.focusActive
        case .focusClosed: return !world.focusActive || world.focusLeaving
        case .hearts: return world.hearts
        case .trayOut: return world.trayOut
        case .target(let t): return world.targets.contains(t)
        case .anyTarget(let ts): return ts.contains { world.targets.contains($0) }
        }
    }

    /// How long a card stays up before it may leave on its own (its action was already done when it appeared): time to read it, scaled by its words, 1.8-4 s.
    static func readingTime(_ s: TutorialStep, name: String) -> TimeInterval {
        let words = [s.head(name), s.line(name)].compactMap { $0 }.joined(separator: " ").split(separator: " ").count
        return min(max(1.2 + 0.25 * Double(words), 1.8), 4)
    }

    /// After a cover (or another screen) had the game: a step whose screen was torn down goes back to the step that leads to it.
    private func resumeTarget(_ s: TutorialStep, _ w: TutorialWorld) -> String? {
        switch s.wait {
        case .focusClosed, .hearts: return (w.focusActive || w.focusLeaving) ? nil : "cuddle.tap"
        case .menuClosed: return w.menuOpen ? nil : "care.heart"
        default: return nil
        }
    }

    /// Reads the world and moves on when the step's wait is true. One step per call, never before `minDwell`.
    func tick(world w: TutorialWorld) {
        if DevArgs.enabled, w != world { NSLog("[tut] step=%@ menu=%d town=%d focus=%d leaving=%d hearts=%d targets=%@", step?.id ?? "-", w.menuOpen ? 1 : 0, w.townOpen ? 1 : 0, w.focusActive ? 1 : 0, w.focusLeaving ? 1 : 0, w.hearts ? 1 : 0, w.targets.sorted().joined(separator: ",")) }
        world = w
        guard let s = step else { maybeStartHungry(world: w); return }
        if paused { wasPaused = true; return }          // another screen or a cover has the game: nothing moves, nothing shows, nothing times out
        let t = now()
        if wasPaused {          // back: the card's clock starts again, and a step whose screen is gone goes back to the step that leads to it
            wasPaused = false; stepStart = t; missingSince = nil
            if let id = resumeTarget(s, w), let i = steps.firstIndex(where: { $0.id == id }), i != index { go(to: i); return }
        }
        if DevArgs.enabled, Int(t.timeIntervalSince1970) % 4 == 0, lastBeat != Int(t.timeIntervalSince1970) { lastBeat = Int(t.timeIntervalSince1970); NSLog("[tut] beat step=%@ targets=%d", s.id, w.targets.count) }
        if w.menuOpen { sawMenuOpen = true } else { sawMenuClosed = true }
        if !Self.satisfied(s.wait, w) { sawUnsatisfied = true }
        // a card never flashes past: when the player acts, the next card follows at once (after `minDwell`); when the action was already done as the card came up, it stays its reading time
        guard t.timeIntervalSince(stepStart) >= (sawUnsatisfied ? Self.minDwell : max(Self.minDwell, Self.readingTime(s, name: name))) else { return }
        if s.wait == .menuClosed, !sawMenuOpen { return }
        // the action is done: the next card comes at once, even when the control it was about has already left the screen (the Let go button goes the moment it is tapped; waiting for it
        // to "come back" held the card for the whole missing-control wait: the 6 s stall after "Let <name> go")
        if Self.satisfied(s.wait, w) {
            missingSince = nil
            if s.id == "hungry.feed" {          // the bag decides what comes next
                steps.append(w.targets.contains("food") ? Self.hungryFood : Self.hungryNoFood)
            }
            advance()
            return
        }
        // a control the step points at that is not on screen: wait a little, then move on (or go back to the step that shows it)
        if let target = s.target, s.kind == .spot, target != "jelmiko", !w.targets.contains(target) {
            if missingSince == nil { missingSince = t }
            if t.timeIntervalSince(missingSince!) >= Self.missingWait {
                switch s.missing {
                case .advance: advance()
                case .back(let id): if let i = steps.firstIndex(where: { $0.id == id }) { go(to: i) }
                }
            }
            return
        }
        missingSince = nil
    }

    // MARK: the first-hungry reminder

    /// Once, the first time the Jelmiko is hungry after the walkthrough was finished (never after Skip: a skipped tutorial is not shown again).
    func maybeStartHungry(world w: TutorialWorld) {
        guard !active, isDone, !defaults.bool(forKey: Self.hungryKey), w.hungry, !w.busy, !w.menuOpen, !w.townOpen, !w.focusActive, !w.trayOut else { return }
        steps = Self.hungrySteps; isHint = true; replay = false
        go(to: 0)
        active = true
        startLoop()
        sync()
    }

    // MARK: plumbing

    private func startLoop() {
        loop?.cancel()
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Self.tickInterval * 1_000_000_000))
                guard let self, self.active else { return }
                if let w = self.worldProvider?() { PerfMeter.span("tutorial.tick") { self.tick(world: w) } }
            }
        }
    }

    /// The idle watcher: the hungry reminder needs a look at the world even when no step is up.
    func startWatching() {
        guard !active, loop == nil, isDone, !defaults.bool(forKey: Self.hungryKey) else { return }
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self else { return }
                if self.active { return }
                if let w = self.worldProvider?() { PerfMeter.span("tutorial.watch") { self.maybeStartHungry(world: w) } }
                if self.active { return }
            }
        }
    }

    private func sync() {
        GameCare.introHold = freezesNeeds || FirstDayTour.shared.armed
        TutorialWindowHost.setVisible(active)
        onChange?()
        if !active, loop == nil { startWatching() }
    }

    /// Wipe / start over: every tutorial flag goes.
    func resetFlags() { for k in Self.allKeys { defaults.removeObject(forKey: k) } }
}
