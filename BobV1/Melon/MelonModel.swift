//
//  MelonModel.swift
//  Observable UI state shared by the SwiftUI screen and the Metal stage controller.
//

import SwiftUI
import Observation

enum MelonStatus: Equatable {
    case starting
    case live
    case paused
    case unavailable(String)
}

@MainActor
@Observable
final class MelonModel {
    /// Game screen (living room, fixed camera) instead of the studio. Fixed for the lifetime of the stage.
    var gameMode: Bool = false
    /// The main menu's empty room: every Jelly is drawn hidden (the stage still needs one to build).
    var hideJellies: Bool = false
    /// The species picker: no room is drawn and the view is transparent; only the Jelly (and what it wears / grows) renders, over the SwiftUI backdrop.
    var cutout: Bool = false
    /// A cutout stage that still draws the worn shoes (the premium pack page: a feet piece must show on the pedestal).
    var shoesInCutout: Bool = false
    /// The Full Game page's hero dance (Start/FullGamePage.swift): a private two-step reactor ticked by the showcase stage; nil everywhere else.
    var heroDancer: EarsReactor?
    /// The Full Game page's celebration (bought while it is open): the stage stops the two-step and gives every Jelmiko the win move (BlobBrain+Win.swift: bounces, arms up, a cheer in his own voice). `heroWon` = the slots already started.
    var heroCelebrate = false
    var heroWon: Set<Int> = []
    var heroStopSent = false
    /// The premium store's two stages: he is a model on a pedestal there, so the phone's tilt and shake never reach him (MelonStage.touchTick).
    var phoneMotionOff: Bool = false
    /// A showcase stand-in (Start/ShowcaseStage.swift): the Jelbie starts at the close-up spot, always awake, noon light, no weather, and nothing of the real save is read or written.
    private(set) var preview: Bool = false
    /// Care actions of the game screen (feed / water / call); ticked by the stage controller.
    let care: GameCare
    /// Touch play of focus mode (pet / pick up / bounce / cheeks reactions, hearts, haptics). See BlobBrain+Touch.swift.
    let touch = TouchPlay()

    // Controls
    var palette: PaletteKey = .blush
    /// The individual shown on the stage (breed, colours, markings, size). Read once when the stage is created.
    var appearance: BlobAppearance = .berry
    /// 0...1
    var firmness: Double = 0.95
    /// 0...1
    var damping: Double = 0.45
    /// A full-screen screen (town, shop, bag, settings, ...) covers the game: GameScreen sets this and the stage drops to 5 fps (the sim keeps its fixed-step time, no catch-up burst on return).
    var coverUp = false
    var paused: Bool = false {
        didSet {
            // Keep the chip in step with the Pause/Resume button.
            if paused, status == .live { status = .paused }
            else if !paused, status == .paused { status = .live }
        }
    }
    var slow: Bool = false
    var showMesh: Bool = false
    /// Bob hops from spot to spot on his own.
    var hopping: Bool = false

    // Status
    var status: MelonStatus = .starting
    /// Set by the integrator when no Metal device / pipeline is available. Also flips `status`.
    var metalUnavailableReason: String? = nil {
        didSet { if let r = metalUnavailableReason { status = .unavailable(r) } }
    }
    var isUnavailable: Bool {
        if case .unavailable = status { return true }
        return metalUnavailableReason != nil
    }

    // Readouts (written by the stage controller, a few times per second)
    var mass: Double = 0               // grams
    var volumePct: Double = 100        // % of rest volume
    var kineticMicroJ: Double = 0      // µJ

    // Mesh counts
    var particles: Int = 0
    var tets: Int = 0
    var seeds: Int = 0

    /// Mirrors `accessibilityReduceMotion`; set by MelonScreen.
    private(set) var reduceMotion: Bool = false

    // One-shot commands: the button handlers only increment; the stage controller
    // compares against the last value it saw in its frame loop.
    var nudgeTick: Int = 0
    var resetTick: Int = 0

    /// `jellyCount`: Jellies in the room (the game asks for `JellyRoster.launchCount()`; the studio and the tests use 1).
    init(jellyCount: Int = 1, preview: Bool = false) {
        care = GameCare(jellyCount: jellyCount, preview: preview)
        self.preview = preview
        // `-MelonPalette <rawValue>` launch argument (screenshots / tests).
        if let raw = UserDefaults.standard.string(forKey: "MelonPalette"), let key = PaletteKey(rawValue: raw) { palette = key }
    }

    // Not isolated: with default MainActor isolation Swift 6.2 makes deinit an isolated deinit (swift_task_deinitOnExecutor), which
    // aborts on the iOS 26.2 runtime ("pointer being freed was not allocated") when the last release is outside a task.
    nonisolated deinit {}

    func nudge() { nudgeTick &+= 1 }
    func reset() { resetTick &+= 1 }

    /// Called by the screen. Raises damping to 0.65 when reduce motion is on (only while it is still the default).
    func applyReduceMotion(_ on: Bool) {
        guard on != reduceMotion else { return }
        reduceMotion = on
        if on, damping == 0.45 { damping = 0.65 }
        else if !on, damping == 0.65 { damping = 0.45 }
    }
}
