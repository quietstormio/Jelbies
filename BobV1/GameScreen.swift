//
//  GameScreen.swift
//  The game: Bob in the living room, full screen. The HUD is a ZStack overlay on top of the stage:
//  small gear (top-left) opens the studio; `hud` is the slot for the care menu (bottom-right).
//

import SwiftUI
import QuartzCore
import AppIntents
import AVFoundation
import simd
import StoreKit

struct GameScreen: View {
    @State private var model = GameScreen.makeGameModel()
    #if DEBUG
    @State private var showStudio = false          // the developer studio cover: debug builds only (its model is built inside StudioHost, only when shown)
    #endif
    @State private var menuOpen = UserDefaults.standard.integer(forKey: "GameMenuOpen") != 0
    @State private var rosterOpen = DevArgs.enabled && UserDefaults.standard.integer(forKey: "RosterOpen") != 0          // (-RosterOpen 1: capture aid, dev-args only)
    @State private var bookOpen = false                       // Voice v1 trick book
    @State private var soundOpen = UserDefaults.standard.integer(forKey: "SoundPanelOpen") != 0      // sound settings panel (-SoundPanelOpen 1: captures)
    @State private var profileWho: Int?          // profile-entry-r1: the Jelmiko whose Profile the roster panel / the name header opened (nil = the usual: the selected one)
    @State private var town: TownScreen? = GameScreen.launchTown()      // Go out: Town / Shop / Track (Store/TownUI.swift)
    @State private var bagContentH: CGFloat = 0
    @State private var bagOpen = UserDefaults.standard.string(forKey: "StoreOpen") == "bag"
    @State private var bagTab: BagSheet.BagTab?               // Dress / Play / Decor open the Bag on that tab, for that Jelbie
    @State private var bagWho: Int?
    @State private var settingsOpen = UserDefaults.standard.integer(forKey: "SettingsOpen") != 0                   // the gear's Settings popover (Accessibility / Studio)
    @State private var a11yOpen = UserDefaults.standard.integer(forKey: "A11yPanelOpen") != 0      // the Accessibility sheet (-A11yPanelOpen 1: captures)
    @Environment(\.accessibilityReduceMotion) private var reduceMotionEnv
    @State private var extrasOpen = false                     // Siri & Lock Screen panel (Live Activity toggles, Siri tip)
    /// Every way into the game (widget links, Siri, the App Group queue) lands here; `apply` runs the routes on the care flows.
    private let router = GameRouter.shared
    private var jellyNames: [String] { model.care.jellies.map(\.name) }
    @State private var openPicker: ConsumableKind?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview          // the system rating sheet (Start/RatingPrompt.swift decides when)
    /// "Welcome back" cover (resume after more than 20 s away; never at a cold launch): up the moment the app goes to the background, so the first frame back is never the half-restored room.
    @State private var welcomeCover = false
    /// The app really went to the background (not just `.inactive`: a permission alert, Control Centre, the app switcher peek, a call banner). Only then is the leave work done and the return work needed.
    @State private var wentBackground = false
    @State private var welcomeLeftAt: Date?
    @State private var welcomeTask: Task<Void, Never>?
    @State private var welcomeSafety: Task<Void, Never>?
    static let welcomeMax: TimeInterval = 3.0, welcomeAway: TimeInterval = 8          // cover: hard max, and the shortest absence that shows it
    /// The "Welcome back" cover is only for a long absence with the room on screen. With the stage paused (a Town screen / Profile is open) the room is hidden and the stage draws no frames,
    /// so the cover would only wait out its 3 s cap over the menu the player came back to.
    static func welcomeCoverSkipped(away: TimeInterval, stagePaused: Bool) -> Bool { away <= welcomeAway || stagePaused }
    @State private var hudTopH: CGFloat = 52          // measured: the top bar, so the open paw menu scrolls inside what is really left
    @State private var hudInfoH: CGFloat = 0          // measured: the info row (sleep-until-morning) under it
    @Environment(\.verticalSizeClass) private var vsc          // .compact = a phone on its side
    private var focus: BlobFocus { model.care.focus }
    /// First return of the day AND only the room or the Town map is up (a meal, bath, competition, park / camp trip, close-up, Play or room arranging keeps the plain return).
    private var menuDueOnReturn: Bool {
        let c = model.care
        let busy = !(town == nil || town == .town) || settingsOpen || c.trayOut || c.meal != nil || c.bath.active || c.tripActive || c.play.active || c.arranging || c.focus.isActive
        return StartFlow.returnShowsMenu(busy: busy)
    }
    /// The app went to `.background`: every sheet / menu / panel / picker is put away at once, no animation (GameCare+BackgroundClose.swift for what stays).
    private func closeEverythingForBackground() {
        var p = HomePanelState(menuOpen: menuOpen, rosterOpen: rosterOpen, bookOpen: bookOpen, soundOpen: soundOpen, bagOpen: bagOpen, settingsOpen: settingsOpen, a11yOpen: a11yOpen, extrasOpen: extrasOpen, openPicker: openPicker, profileWho: profileWho, town: town)
        p.closeForBackground(purchasing: !SpringStore.shared.busyIDs.isEmpty, competing: model.care.competitionOn)
        var t = Transaction(animation: nil); t.disablesAnimations = true
        withTransaction(t) {
            menuOpen = p.menuOpen; rosterOpen = p.rosterOpen; bookOpen = p.bookOpen; soundOpen = p.soundOpen; bagOpen = p.bagOpen
            settingsOpen = p.settingsOpen; a11yOpen = p.a11yOpen; extrasOpen = p.extrasOpen; openPicker = p.openPicker; profileWho = p.profileWho; town = p.town
        }
        model.care.closePanelsForBackground()
    }
    /// Out somewhere (a Town screen, a race / show / volleyball, the café, the park, the groomer): the game clock runs faster (DayClock.setOutingRate).
    private var outing: Bool {
        let c = model.care
        return town != nil || c.race.active || c.show.active || c.volley.active || c.cafe.active || c.park.active || c.groom.active
    }
    /// Back home from a race / show / volleyball / the park: the game clock moves ahead `returnHomeAdvanceHours` with a short light sweep (DayClock.advance; no sweep under Reduce Motion).
    private func cameHomeNudge() {
        DayClock.shared.advance(sweep: !a11yMotionReduced)
    }
    /// Town / Shop / Track, the gear's Settings and the Studio cover the whole game (the sheets leave part of it visible, so they do not count).
    private var covered: Bool {
        #if DEBUG
        return town != nil || settingsOpen || showStudio
        #else
        return town != nil || settingsOpen
        #endif
    }
    /// The screen in front of the room for the message bar (UI/GameMessageCenter.swift): nil in the room and in every scene; ids as the tip cards' `TipPlace.of`.
    private var messagePage: String? {
        if model.care.wallAlbumOpen || PhotoMode.shared.albumOpen { return "album" }
        if settingsOpen { return "settings" }
        guard let t = town else { return nil }
        switch t {
        case .town: return "town"
        case .shop: return "shop"
        case .track: return "race"
        case .studio: return "show"
        case .condition: return "profile"
        case .friends: return "friends"
        case .volley: return "volley"
        }
    }
    /// What the rating ask checks before it may fire: the plain room and nothing in front of it.
    private var ratingScene: RatingRules.Scene {
        let c = model.care
        let away = town != nil || c.race.active || c.show.active || c.volley.active || c.cafe.active || c.park.active || c.groom.active || c.tripActive || c.raceWait != nil
        let menus = menuOpen || rosterOpen || bookOpen || soundOpen || bagOpen || settingsOpen || a11yOpen || extrasOpen || openPicker != nil || profileWho != nil
            || !TipBook.shared.holds.isEmpty || TipBook.shared.current != nil || Tutorial.shared.holdsGame || Tutorial.shared.active || FirstDayTour.shared.holdsGame
            || PhotoMode.shared.active || c.wallAlbumOpen || PhotoMode.shared.albumOpen || welcomeCover || LaunchGate.shared.visible || StartFlow.shared.phase != .game
            || c.select.sheetOpen || c.guestBook.phase != .away
        #if DEBUG
        let studio = showStudio
        #else
        let studio = false
        #endif
        return RatingRules.Scene(home: !away, active: scenePhase == .active, overlayOpen: menus || studio,
                                 micOpen: c.voice.isListening || c.voice.micLive,
                                 busy: c.trayOut || c.meal != nil || c.bath.active || c.play.active || c.arranging || c.focus.isActive || c.nightSkip.active || GameCare.introHold)
    }
    private var a11yMotionReduced: Bool { reduceMotionEnv || A11ySettings.shared.reduceMotion }
    private var cleaning: Bool { model.care.bath.active }
    private var racing: Bool { model.care.tripActive || model.care.play.active }          // (Play mode hides the HUD like a trip: Done is its way out)
    /// iPhone on its side, the first-day tour's intro card is up: the top HUD row (settings / sound, coins, profile) is not drawn.
    private func hidesTopRowForTourIntro(landscape: Bool) -> Bool {
        !HUDLayout.isPad && Tutorial.shared.shownStep?.kind == .intro && Tutorial.shared.introHidesTopRow
    }
    private func hidesHeartForTourIntro(landscape: Bool) -> Bool {
        landscape && !HUDLayout.isPad && Tutorial.shared.shownStep?.kind == .intro && Tutorial.shared.introCoversHeart
    }

    /// Tells the message bar (and the tip cards) where the HUD's top rows end: the settings / coin row, plus the "Sleep until morning" pill when it is up. Never above the default band.
    private func updateMessageTop() {
        let info: CGFloat = (focus.isActive || cleaning || racing) ? 0 : hudInfoH
        GameMessageLayout.hudBottom = max(GameMessageLayout.defaultHudBottom, 8 + hudTopH + (HUDLayout.isPad ? 16 : 8) + (info > 0 ? info + 8 : 0))
    }

    private func setUpSelect() {
        let sel = model.care.select
        if let l = SelectPreview.blobsFromLaunchArguments() { sel.setBlobs(l) }
        let light = UIImpactFeedbackGenerator(style: .light), crisp = UIImpactFeedbackGenerator(style: .rigid)
        sel.onDrawStart = { light.impactOccurred(intensity: 0.6); AudioHub.shared.play(.select) }      // a light tick as the outline starts
        sel.onMeet = { crisp.impactOccurred(intensity: 0.9) }          // a crisp tap when the halves meet
        // Voice: a light tick as he starts and stops listening (works roaming; HapticDriver is only warm in focus mode)
        let voiceTick = UIImpactFeedbackGenerator(style: .light)
        voiceTick.prepare()                                  // warm, so the tick lands on the touch-down frame
        model.care.voice.mode.onOpen = { AudioHub.shared.micListening(true) }                    // the duck stays instant at finger-down
        model.care.voice.onLive = { voiceTick.impactOccurred(intensity: 0.6); voiceTick.prepare() }          // the tick waits for the mic's first buffer
        model.care.voice.mode.onClose = { [weak voice = model.care.voice] in
            if voice?.micLive == true { voiceTick.impactOccurred(intensity: 0.6); voiceTick.prepare() }       // no close tick for a press that never went live
            AudioHub.shared.micListening(false)
        }
        model.care.voice.prewarm()
    }

    /// Which overlays are over the Metal view right now (PerfMeter ctx note).
    private var perfOverlayTags: [String] {
        var t: [String] = []
        if menuOpen { t.append("menu") }
        if rosterOpen { t.append("roster") }
        if bookOpen { t.append("book") }
        if soundOpen { t.append("sound") }
        if bagOpen { t.append("bag") }
        if settingsOpen { t.append("settings") }
        if a11yOpen { t.append("a11y") }
        if extrasOpen { t.append("extras") }
        if openPicker != nil { t.append("picker") }
        if let town { t.append("town-\(town)") }
        if model.care.arranging { t.append("place") }
        return t
    }

    var body: some View {
        ZStack {
            MelonStage(model: model)
                .ignoresSafeArea()
                .accessibilityHidden(covered)          // Town / Shop / Track / Settings cover the room: VoiceOver must not reach the Jelbies underneath
                .onChange(of: perfOverlayTags, initial: true) { _, tags in PerfOverlay.set(tags) }          // PerfMeter ctx: which overlays are up

            // dim scrim behind the care / Go out menus; a tap anywhere outside collapses them
            Color(red: 0.30, green: 0.20, blue: 0.14)
                .opacity(menuOpen ? 0.22 : 0)
                .ignoresSafeArea()
                .allowsHitTesting(menuOpen)
                .onTapGesture { withAnimation(CareMenu.spring) { menuOpen = false } }
                .animation(.easeInOut(duration: 0.25), value: menuOpen)
                .accessibilityHidden(true)          // the menus carry an Escape action instead

            TouchHeartsView(play: model.touch, care: model.care).photoHidden()

            SelectionOverlay(select: model.care.select).photoHidden()

            VoiceGlow(voice: model.care.voice, care: model.care).photoHidden()
            VoiceFeedbackView(voice: model.care.voice, care: model.care).photoHidden()

            GreetHeartsView(care: model.care).photoHidden()          // Pip's and Moss's greeting hearts

            ThoughtBubbleView(care: model.care) { action in
                switch action {
                case .feed: withAnimation(CareMenu.spring) { menuOpen = true; openPicker = .food }
                case .drink: withAnimation(CareMenu.spring) { menuOpen = true; openPicker = .drink }
                case .comeHere, .clean: break            // GameCare.tapBubble already called him / started the clean-up
                }
            }.photoHidden().opacity(model.care.play.active || model.care.pickerShowing ? 0 : 1).allowsHitTesting(!model.care.pickerShowing)          // (no needs bubbles over the ball game, nor under an open Feed / Drink row)

            RoarBubbleView(care: model.care, ids: Array(0..<max(model.care.jellyCount, 1))).photoHidden()          // the bears' roar bubble: a cute bear picture (Needs/RoarBubbleView.swift)
            SigSparkleView(care: model.care, ids: Array(0..<max(model.care.jellyCount, 1))).photoHidden()          // the species signature moves' sparkles (Needs/SigSparkleView.swift)
            MusicBubbleView(care: model.care).photoHidden()          // the dancers' music-note thought bubbles (Music Ears, Needs/MusicBubbleView.swift)

            CuddleNoticePoster(care: model.care, touch: model.touch)          // the close-up's "too hungry to cuddle" line goes to the one message bar (UI/GameMessageCenter.swift, with the sound captions)

            RefusalLabel(care: model.care).photoHidden()

            // HUD
            GeometryReader { g in
            let hudSize = CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
            let ps = HUDLayout.padScale(size: hudSize)          // 1 on iPhone; about 1.1-1.3 on iPad (from the measured short side)
            let landscapeHUD = HUDLayout.isLandscape(vsc: vsc, size: hudSize)
            ZStack {
                VStack {
                    HStack {
                        if focus.showsRelease {
                            ReleaseButton(name: model.care.focusGroup.ids.count == 1 ? model.care.jelly(model.care.focusGroup.ids[0])?.name : nil) { withAnimation(CareMenu.spring) { model.care.release() } }
                                .transition(.move(edge: .leading).combined(with: .opacity))
                            GameCircleButton(systemName: "person.crop.circle", label: "Profile") {
                                AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.25)) { town = .condition }
                            }
                            .accessibilityIdentifier("focus-card")
                            .transition(.opacity)
                        } else if !focus.isActive, !cleaning, !racing {
                            GlassEffectContainer(spacing: 8) {
                                HStack(spacing: 0) {
                                    HUDGlassIcon(systemName: "gearshape", label: "Settings") {
                                        AudioHub.shared.uiTap()
                                        withAnimation(CareMenu.spring) { soundOpen = false; extrasOpen = false; menuOpen = false }; settingsOpen = true
                                    }
                                    .accessibilityValue(settingsOpen ? "expanded" : "collapsed")
                                    .accessibilityIdentifier("settings-button")
                                    HUDGlassIcon(systemName: soundOpen ? "speaker.wave.2.fill" : "speaker.wave.2", label: "Sound") {
                                        AudioHub.shared.uiTap()
                                        withAnimation(CareMenu.spring) { soundOpen.toggle(); if soundOpen { extrasOpen = false; settingsOpen = false } }
                                    }
                                    .accessibilityIdentifier("sound-button")
                                }
                                .padding(.horizontal, 4)
                                .hudFrost(in: .capsule)
                                .tutorialDim("hud-top-left")          // (inside the iPad scale, so the frame it reports is the drawn one)
                            }
                            .scaleEffect(ps, anchor: .topLeading)          // (iPad only; 1 = no change)
                            .transition(.opacity)
                        }
                        Spacer()
                        if !focus.isActive, !cleaning, !racing {
                            GlassEffectContainer(spacing: 8) {
                                HStack(spacing: 8) {
                                    DropsPill(wallet: model.care.bath.wallet, glass: true).tutorialDim("hud-drops")
                                    RosterButton(care: model.care, open: $rosterOpen).tutorialDim("hud-roster")
                                }
                            }
                            .scaleEffect(ps, anchor: .topTrailing)
                            .transition(.opacity)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hudTopH = $0 * ps; updateMessageTop() }
                    .onChange(of: Tutorial.shared.shownStep?.kind == .intro, initial: true) { _, v in GameMessageCenter.shared.tourHold = v }          // (the notice bar waits while the intro card is up: not behind it, not beside it)
                    .opacity(hidesTopRowForTourIntro(landscape: landscapeHUD) ? 0 : 1)          // (a phone on its side: the tour's intro card stands at the top edge, so the top row is not drawn under it; it fades back with the next step)
                    .allowsHitTesting(!hidesTopRowForTourIntro(landscape: landscapeHUD))
                    .animation(.easeInOut(duration: 0.3), value: hidesTopRowForTourIntro(landscape: landscapeHUD))
                    .accessibilityElement(children: hidesTopRowForTourIntro(landscape: landscapeHUD) ? .ignore : .contain)          // (not drawn: not read out either)
                    .accessibilitySortPriority(4)          // VoiceOver order: top bar, left rail (book, bag, Go out, mic), then the paw
                    if !focus.isActive, !cleaning, !racing {
                        HStack(spacing: 8) { SleepUntilMorningButton(care: model.care); Spacer() }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hudInfoH = $0; updateMessageTop() }
                            .frame(height: landscapeHUD ? 0 : nil, alignment: .top)          // (a phone on its side: the "Sleep until morning" button hangs below the top bar at the LEFT, beside the care column, and takes no height from it: with it in the flow the column lost a row at night)
                    }
                    Spacer()
                    if focus.showsDock {
                        FocusHint()
                            .padding(.bottom, 18)
                            .transition(.opacity)
                    }
                    if !cleaning, !racing {
                        HStack(alignment: .bottom, spacing: 10) {
                            // LEFT RAIL: the trick book, the bag, Go out (a menu) and the mic (at the bottom)
                            GlassEffectContainer(spacing: 8) {
                                VStack(spacing: 0) {
                                    VoiceBookButton { bookOpen = true }
                                    if !focus.isActive { BagButton(store: model.care.store) { bagTab = nil; bagWho = nil; bagOpen = true }.tutorialTarget("bag") }
                                    if !focus.isActive {
                                        GoOutButton { withAnimation(.easeInOut(duration: 0.25)) { town = .town } }.tutorialTarget("goout")
                                    }
                                    Capsule().fill(CareMenu.brown.opacity(0.22)).frame(width: 28, height: 1.5).padding(.vertical, 4)
                                    VoiceMicButton(voice: model.care.voice, openBook: { bookOpen = true })
                                        .overlay(alignment: .topLeading) {
                                            VoiceTip(voice: model.care.voice).fixedSize().offset(y: -86)
                                        }
                                }
                                .padding(.vertical, 6)
                                .frame(width: HUDTuning.railWidth)
                                .hudFrost(in: .capsule)
                                .tutorialDim("hud-rail")          // (inside the iPad scale, so the frame it reports is the drawn one)
                            }
                            .scaleEffect(ps, anchor: .bottomLeading)          // (iPad only)
                            .accessibilityElement(children: .contain)
                            .accessibilitySortPriority(3)
                            Spacer()
                            // RIGHT: the one main control (group / individual), alone
                            if !focus.isActive {
                                careSlot(padScale: ps, hudWidth: hudSize.width)
                                .opacity(hidesHeartForTourIntro(landscape: landscapeHUD) ? 0 : 1)          // (the sideways intro card reaches the heart: it is not drawn under it)
                                .allowsHitTesting(!hidesHeartForTourIntro(landscape: landscapeHUD))
                                .animation(.easeInOut(duration: 0.3), value: hidesHeartForTourIntro(landscape: landscapeHUD))
                                .transition(a11yMotionReduced ? .opacity : .scale(scale: 0.5, anchor: .bottomTrailing).combined(with: .opacity))
                                .accessibilityElement(children: .contain)
                                .accessibilitySortPriority(1)
                            }
                        }
                        .padding(.bottom, HUDLayout.lift(size: CGSize(width: g.size.width, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom), safeBottom: g.safeAreaInsets.bottom, compact: landscapeHUD))
                    }
                }
                .animation(CareMenu.spring, value: focus.phase)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .jHUDCap()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { HUDLayout.measuredInsets = UIEdgeInsets(top: g.safeAreaInsets.top, left: g.safeAreaInsets.leading, bottom: g.safeAreaInsets.bottom, right: g.safeAreaInsets.trailing); HUDLayout.measuredSize = CGSize(width: $0.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: $0.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom) }
            .environment(\.a11yAvailableHeight, max(120, g.size.height - 16 - hudTopH - (landscapeHUD ? 0 : hudInfoH) - 24    // (a phone on its side: the "Sleep until morning" button sits at the LEFT, beside the column, so it takes no height from it) 16 = HUD vertical padding, 24 = VStack gaps; then the paw's lift
                - HUDLayout.lift(size: CGSize(width: g.size.width, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom), safeBottom: g.safeAreaInsets.bottom, compact: landscapeHUD)))
            }.photoHidden()
            .opacity(model.care.nightSkipOn || model.care.arranging ? 0 : 1)          // "Sleep until morning": the HUD is away until the morning has been shown; arranging the room hides it too
            .allowsHitTesting(!model.care.nightSkipOn && !model.care.arranging)
            .accessibilityHidden(model.care.arranging || covered)          // (and under a Town screen or Settings)
            .animation(.easeInOut(duration: 0.6), value: model.care.nightSkipOn)
            .animation(.easeInOut(duration: 0.2), value: model.care.arranging)

            if model.care.cancelPill, !PhotoMode.shared.active {          // every group action: Cancel from its first second (GameCare+FocusCancel.swift)
                CancelPill { withAnimation(CareMenu.spring) { model.care.cancelGroupAction() } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 30)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if town == nil { TipAnchor("powerup", ready: false) }          // the room is up: the power-up tip (asked for by GameCare when the meal is over) may show
            PlayChrome(care: model.care)          // Play mode: the flick surface, Done, hearts (Play/PlayChrome.swift)

            BathChrome(care: model.care)

            RaceChrome(care: model.care)          // Jelly Circuit: numerals, foot buttons, placings card, the white fade

            ShowChrome(care: model.care)          // Jelly Show: the Look / Dance / Trick rounds and the results on the stage, the white fade

            CafeChrome(care: model.care)          // the café outing: the menu card, Head home, the white fade

            ParkChrome(care: model.care)          // the park outing: the picker, the visitors' cards, Go home, the white fade

            GroomChrome(care: model.care)          // the Jelly Spa: the tier menu, the shop-front cut-scene, the reveal banner

            GuestChrome(care: model.care)          // a friend over at home: his card (a tap on him)

            VolleyChrome(care: model.care)          // Jelly Volleyball: score, controls, results, the white fade

            if model.care.arranging, model.care.wallEdit == nil { ArrangeOverlay(care: model.care) }          // decor: drag the room's pieces about
            TrophyCaseOverlay(care: model.care)          // the trophy case card + the engraved plate (Trophies/TrophyCase.swift)
            if let session = model.care.wallEdit { WallEditorOverlay(care: model.care, session: session) }          // the wall picture: drag, size, frame, Done (Photo/WallEditorOverlay.swift)

            if PhotoMode.shared.active { PhotoModeView(care: model.care) }          // Photo mode: HUD hidden, the bar, the camera fingers

            if town != nil {                     // Go out: Town / Shop / Track
                TownFlow(care: model.care, screen: $town, who: profileWho ?? model.care.targetJelly, cafe: { model.care.requestCafe() }, park: { model.care.requestPark() }, groom: { model.care.requestGroom() }, feed: { withAnimation(CareMenu.spring) { menuOpen = true; openPicker = .food } }, drink: { withAnimation(CareMenu.spring) { menuOpen = true; openPicker = .drink } }) { withAnimation(.easeInOut(duration: 0.25)) { town = nil } }
                    .transition(.opacity)
            }

            // (the come-here tutorial card is retired: he knows "come here" from the start)

            RosterPanel(care: model.care, open: $rosterOpen, onPick: { id in model.care.rosterPick(id) }, onProfile: { id in openProfile(id) })
                .padding(.top, 8)

            homePanels
        }
        .background(Color.black)
        .onAppear {
            A11ySettings.shared.systemReduceMotion = reduceMotionEnv
            setUpSelect(); model.care.touchPlay = model.touch
            DayClock.shared.snapToNow()          // the room is on the real clock before the first frame (no catch-up sweep), and before the bedtime check
            model.care.launched()
            Self.installTutorial(model.care)          // the tutorial (Tutorial/): where the Jelmiko and the world are, then begin / resume it
            FirstDayTour.shared.roomReady(name: model.care.jellies.first?.name)          // a new game's first day (or Watch the opening): the tutorial starts over this room (Start/FirstDayTour.swift)
            Self.devAdoptNow(model.care)
            model.care.store.grantStarterIfNeeded()          // first open: the starter Drops, once
            AudioHub.shared.start()
            AudioHub.shared.setTownScene(currentMusicScene)
            PlayToyRegistry.registerBuiltIns()
            let care = model.care
            let toTrack: (Int) -> Void = { id in                 // Siri "race": the Track panel for that Jelbie (its Race button), like the voice command
                guard !care.raceBusy, !care.cafe.active, !care.focus.isActive, !care.arranging, !care.bath.active, !care.trayOut else { care.openJelly(id); return }
                care.rosterPick(id, quietHop: true); care.requestTown(.track)
            }
            router.onRace = toTrack
            router.onNoFood = { A11yAnnounce.say(GameRouter.noFoodLine); withAnimation(CareMenu.spring) { menuOpen = true; openPicker = .food } }          // Siri feed with an empty bag: the Feed row, "none left", spoken
            router.onGoodnight = { care.goodnight() }                 // Siri "goodnight": the voice goodnight flow (every Jelbie to bed)
            router.drainQueued()                                                                       // the widget's Water button pressed while the app was not running (a cold launch never sees `.active` after a background)
            router.apply(care: model.care)                                                             // a Siri route that launched the app cold
            // Not needed for the first frame: after it (the Continue path built all of this inside onAppear).
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                Ears.shared.launch(care: model.care)
                LiveActivities.shared.cleanUp(names: jellyNames)                                       // orphans from a killed run; adopt a live nap / Pep card
                try? await Task.sleep(for: .milliseconds(900))
                model.care.widget.publish(model.care.widgetInputs(), force: true, render: false)          // the snapshot (names) is on disk before Siri is asked to learn them: a just-adopted / renamed Jelbie is known at once
                model.care.widget.onNamesChanged = { JelbiesShortcuts.updateAppShortcutParameters() }          // later renames / adoptions
                JelbiesShortcuts.updateAppShortcutParameters()                                         // Siri learns the Jelbies' names for "Feed Pip in Jelbies"
            }
        }
        .onChange(of: StartFlow.shared.homeArrivalTick) { _, _ in          // a Jelmiko just bought / restored came HOME (SpringStore.deliverOwned): the same saves as a Camp visit that changed home, then one rebuild
            model.care.leftActive(); model.care.voice.training.save(); model.care.voice.cancel()
            StartFlow.shared.rebuildRoom()
        }
        #if targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PackCaptureTap"))) { n in          // capture aid: the Spring harness's `tap what=pack:camp` visits Jelmiko Camp from the room
            if (n.userInfo?["what"] as? String) == "camp" { model.care.requestCamp() }
        }
        #endif
        .onChange(of: reduceMotionEnv) { _, on in A11ySettings.shared.systemReduceMotion = on }          // camera / effects only; the jelly physics never changes
        .fullScreenCover(isPresented: $settingsOpen) {
            SettingsScreen(
                mainMenu: {
                    model.care.leftActive(); model.care.voice.training.save(); model.care.voice.cancel()          // the same saves as leaving the app
                    settingsOpen = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { withAnimation(.easeInOut(duration: 0.4)) { StartFlow.shared.returnToMenu() } }
                },
                resetSave: {
                    model.care.leftActive(); model.care.voice.training.save()          // the old save survives a back-out of the picker, so save it as the menu paths do
                    model.care.voice.cancel()
                    settingsOpen = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { StartFlow.shared.startOver() }
                },
                openPhoto: {
                    settingsOpen = false; menuOpen = false; soundOpen = false; extrasOpen = false; rosterOpen = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { PhotoMode.shared.open(care: model.care) }          // after the Settings cover is gone
                },
                watchOpening: {
                    model.care.leftActive(); model.care.voice.training.save(); model.care.voice.cancel()          // the same saves as leaving for the menu
                    settingsOpen = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { withAnimation(.easeInOut(duration: 0.4)) { StartFlow.shared.replayOpening() } }          // after the Settings cover is gone; no picker, no save changes
                },
                openShop: {
                    settingsOpen = false; menuOpen = false; soundOpen = false; extrasOpen = false; rosterOpen = false
                    ShopTab.pending = .tricks          // Music Ears is a page in the Tricks tab
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { withAnimation(.easeInOut(duration: 0.25)) { town = .shop } }          // after the Settings cover is gone
                },
                care: model.care,
                close: { settingsOpen = false })
            #if DEBUG
            .developerStudio { settingsOpen = false; model.paused = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showStudio = true } }
            #endif
        }
        .sheet(isPresented: $a11yOpen) {
            AccessibilitySettingsView { a11yOpen = false }
                .presentationDetents(vsc == .compact ? [.large] : [.large, .medium])
                .padSheetSizing()
                .presentationBackground(SK.cream)
        }
        .onChange(of: router.serial) { _, _ in router.apply(care: model.care) }                       // Siri in-process, a drained queue
        .onChange(of: scenePhase) { _, p in
            if p == .active {
                guard wentBackground else {
                    LiveActivities.shared.returnedActive(names: jellyNames, colors: model.care.jellyColorKeys, nobodyAsleep: !model.care.anySleepingOrWanted)          // an `.inactive` blip may have raised the nap card: end it if nobody sleeps
                    return
                }          // an `.inactive` blip (alert, Control Centre, app-switcher peek): nothing was torn down, nothing to rebuild
                wentBackground = false
                if menuDueOnReturn {          // the first return of the day: the main menu (Continue rebuilds the room from the save, which applies the time away once; so not here)
                    DayClock.shared.snapToNow(); AudioHub.shared.setForeground(true); Ears.shared.setForeground(true)
                    LiveActivities.shared.returnedActive(names: jellyNames, colors: model.care.jellyColorKeys, nobodyAsleep: !model.care.anySleepingOrWanted)
                    withAnimation(.easeInOut(duration: 0.4)) { StartFlow.shared.returnToMenu() }
                    return
                }
                model.care.skipNightCutscene(force: true)          // back mid "Sleep until morning": finish the skip now
                DayClock.shared.snapToNow()          // light, music bucket and night state jump to the real clock (no sweep), before the bedtime check and the director see the foreground
                model.care.voice.sceneBecameActive()          // a failed first-run speech download / a permission changed in Settings is retried
                model.care.returnedActive()          // time away: needs, dirt, sparkle (once per return) + the greeting
                AudioHub.shared.setForeground(true)
                AudioHub.shared.setTownScene(currentMusicScene)          // re-derive from the truth on every return: a stale café scene can never keep the room's sounds muted
                Ears.shared.setForeground(true)
                LiveActivities.shared.returnedActive(names: jellyNames, colors: model.care.jellyColorKeys, nobodyAsleep: !model.care.anySleepingOrWanted)          // by day the nap card says good morning; woken in game: gone
                router.drainQueued()                                                                   // the widget's Water button / an intent run while away
                router.apply(care: model.care)
            } else if p == .background {          // (.inactive is the system's permission alert or a swipe: nothing is torn down, the listen is not cut)
                wentBackground = true
                closeEverythingForBackground()          // owner 12-14: a menu up when he leaves is down when he returns (never on .inactive)
                model.care.leftActive(); model.care.voice.training.save(); model.care.voice.cancel()
                DayClock.shared.leaving()
                AudioHub.shared.setForeground(false)
                Ears.shared.setForeground(false)
                LiveActivities.shared.leftActive(names: jellyNames, colors: model.care.jellyColorKeys)          // (also raised on `.inactive` below)
            } else if p == .inactive, model.care.anySleepingOrWanted {          // ActivityKit only starts an activity while the app is still in the foreground: ask for the nap card now, not from `.background`
                LiveActivities.shared.leftActive(names: jellyNames, colors: model.care.jellyColorKeys)
            }
        }
        .onChange(of: model.care.voice.bookRequest) { _, _ in bookOpen = true }       // the mic cannot be used: the trick book opens instead
        .onChange(of: bookOpen) { _, on in model.care.select.sheetOpen = on || rosterOpen }
        .sheet(item: Binding(get: { model.care.voice.notice }, set: { if $0 == nil { model.care.voice.dismissNotice() } })) { n in
            VoiceNoticeSheet(notice: n, primary: { model.care.voice.explainerContinue() },
                             openBook: { model.care.voice.dismissNotice(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { bookOpen = true } },
                             close: { model.care.voice.dismissNotice() })          // sheet size / detents: VoiceNoticeSheet.swift
                .presentationBackground(FocusStyle.cream)
        }
        .sheet(isPresented: $bookOpen) {
            VoiceTrickBook(voice: model.care.voice) { bookOpen = false }
                .presentationDetents(vsc == .compact || HUDLayout.isPad ? [.large] : [.medium, .large])
                .trickBookSheetSizing()          // iPad: page card; a small iPad sideways gets the centred form card so the page does not cover the HUD pills
                .presentationBackground(FocusStyle.cream)
        }
        .onChange(of: model.care.cafe.inScene) { _, on in AudioHub.shared.setTownScene(on ? CafeTuning.music : GameScreen.townMusic(town)) }
        .onChange(of: model.care.park.inScene) { _, on in AudioHub.shared.setTownScene(on ? ParkTuning.music : GameScreen.townMusic(town)) }
        .onChange(of: model.care.volley.inScene) { _, on in AudioHub.shared.setTownScene(on ? .volley : GameScreen.townMusic(town)); AudioHub.shared.beachAmbience(on) }
        .onChange(of: model.care.volley.winMusic) { _, _ in AudioHub.shared.setTownScene(currentMusicScene) }
        .onChange(of: TutorialSignals.shared.closeTown) { _, _ in if town != nil { withAnimation(.easeInOut(duration: 0.25)) { town = nil } } }
        .onChange(of: town) { _, t in
            TutorialSignals.shared.townOpen = t != nil
            #if targetEnvironment(simulator)
            RaceDepartProbe.mark("town \(String(describing: t))")
            #endif
            if t == nil { profileWho = nil }
            model.paused = t != nil; AudioHub.shared.setTownScene(GameScreen.townMusic(t))
        }
        .onChange(of: outing) { _, on in DayClock.shared.setOutingRate(on) }
        .task {          // the rating ask: a cuddle's hearts are a happy moment (a race / Show win arms it in GameCare); then ~3 s of calm at home, once (Start/RatingPrompt.swift)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if !model.touch.hearts.isEmpty { RatingPrompt.shared.noteHappy() }
                if RatingPrompt.shared.armed, model.touch.hearts.isEmpty, RatingPrompt.shared.tick(ratingScene) { requestReview() }
            }
        }
        // home from a competition or the park: the day moves on a little (one nudge per return; each place has its own flag)
        .onChange(of: model.care.race.active) { was, on in if was && !on { cameHomeNudge() } }
        .onChange(of: model.care.show.active) { was, on in if was && !on { cameHomeNudge() } }
        .onChange(of: model.care.volley.active) { was, on in if was && !on { cameHomeNudge() } }
        .onChange(of: model.care.park.active) { was, on in if was && !on { cameHomeNudge() } }
        .onChange(of: messagePage) { _, p in GameMessageCenter.shared.gamePage = p }          // lines belong to the screen they were said on
        .onChange(of: covered) { _, c in model.coverUp = c; model.care.roomCovered = c }          // a full-screen screen hides the room: the stage renders at 5 fps until it closes (MelonController.applyFrameRate)
        .onAppear { GameMessageCenter.shared.gamePage = messagePage; model.coverUp = covered; model.care.roomCovered = covered; DayClock.shared.setOutingRate(outing) }
        .onChange(of: bagOpen) { _, on in model.care.select.sheetOpen = on || rosterOpen || bookOpen; if !on { bagTab = nil; bagWho = nil } }
        .overlay { RoomSwitchVeil(care: model.care) }
        .overlay { if MoveClockOverlay.on { MoveClockView() } }          // (-MoveClockOverlay 1: the game clock of the logs, for cutting strips)
        .overlay {
            WelcomeCoverArt(running: welcomeCover).opacity(welcomeCover ? 1 : 0).allowsHitTesting(welcomeCover)          // always built, only its opacity changes: instant in, 0.25 s out
                .animation(welcomeCover ? nil : .easeOut(duration: 0.25), value: welcomeCover)
                .accessibilityElement(children: .ignore).accessibilityLabel("Welcome back")
                .accessibilityHidden(!welcomeCover)          // (after the element: hidden underneath it left "Welcome back" and "Loading Your Jelly Pet" in the tree while the cover is off)
        }
        .onChange(of: welcomeCover) { _, on in
            if on { TutorialSignals.shared.welcomeCover = true; TipBook.shared.noteCover() }          // a tip card up under the cover is taken back at once (its flag too: nothing is lost if the app is killed away)
            else {          // the cover fades out over 0.25 s: cards and tutorial steps come back only once it is gone
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(320))
                    if !welcomeCover { TutorialSignals.shared.welcomeCover = false }
                }
            }
        }
        .onChange(of: scenePhase) { _, p in
            switch p {
            case .background:
                welcomeTask?.cancel(); welcomeSafety?.cancel()          // leaving again while the cover is still up re-arms it from now
                welcomeLeftAt = Date()
                AudioHub.shared.holdEffects(true)          // effects stay silent under the cover
                welcomeCover = true
            case .active:
                welcomeSafety?.cancel()
                if welcomeCover {          // whatever happens below, 3 s after becoming active the cover is gone and effects are released
                    welcomeSafety = Task { @MainActor in
                        try? await Task.sleep(for: .seconds(GameScreen.welcomeMax + 0.1))
                        guard !Task.isCancelled else { return }
                        AudioHub.shared.holdEffects(false)
                        welcomeCover = false
                    }
                }
                guard let left = welcomeLeftAt else { break }
                welcomeLeftAt = nil
                welcomeTask?.cancel()
                if GameScreen.welcomeCoverSkipped(away: Date().timeIntervalSince(left), stagePaused: model.paused) { welcomeSafety?.cancel(); welcomeCover = false; AudioHub.shared.holdEffects(false); break }          // (a full-screen screen such as the Profile / its trophies sheet pauses the stage: no frames will come, and the room is not showing; trophy-loading-r1)
                let ticks0 = ResumeFrames.ticks
                welcomeTask = Task { @MainActor in
                    let t0 = Date()
                    try? await Task.sleep(for: .milliseconds(600))          // min 0.6 s: never a flash
                    // ready = music/session back AND the stage drew at least 2 fresh frames since we came back; hard max 3.0 s
                    while !Task.isCancelled, Date().timeIntervalSince(t0) < GameScreen.welcomeMax, !(model.paused || (AudioHub.shared.resumeReady && ResumeFrames.ticks >= ticks0 &+ 2)) { try? await Task.sleep(for: .milliseconds(50)) }
                    guard !Task.isCancelled else { return }
                    welcomeSafety?.cancel()
                    AudioHub.shared.holdEffects(false)
                    welcomeCover = false
                }
            default: break
            }
        }
        .overlay { GuestArrivalOverlay(care: model.care) }
        .overlay { NightSkipVeil(care: model.care) }
        .overlay { if BubbleWand.shared.active { BubbleLayerRepresentable().ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) } }          // the bubble wand's bubbles (Toys/)
        .overlay(alignment: .trailing) {          // iPad: the Bag is a side card (the room stays visible beside it), not a bottom sheet
            if HUDLayout.isPad, bagOpen {
                GeometryReader { g in
                    let panelW = min(g.size.width - 32, max(500, min(600, g.size.width * 0.42)))
                    let padS = min(HUDLayout.padCardScale(size: HUDLayout.measuredSize), max(1, panelW / 380), max(1, g.size.height / 760))          // the panel's content is laid out at about a phone's width and drawn this much bigger (bigger tiles, text, rows to fill the height)
                    let hugH = bagContentH > 0 ? min(g.size.height, (bagContentH * padS).rounded(.up)) : g.size.height          // the panel ends under its content (a long list fills the height and scrolls)
                    PadScaled(scale: padS) {
                        BagSheet(care: model.care, who: bagWho ?? model.care.targetJelly, tab: bagTab, contentHeight: { bagContentH = $0 }) { withAnimation(CareMenu.spring) { bagOpen = false } }
                    }
                        .background(SK.cream)
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 14, y: 4)
                        .frame(width: panelW, height: hugH)
                        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { GameCare.bagPanel = $0 }          // room walkers keep clear of the panel (the tour card's keep-out)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.top, (56 + 20 * HUDLayout.padScale(size: HUDLayout.measuredSize)).rounded()).padding(.bottom, (72 * HUDLayout.menuScale(padScale: HUDLayout.padScale(size: HUDLayout.measuredSize), tight: HUDLayout.measuredSize.width > HUDLayout.measuredSize.height) + 26).rounded()).padding(.trailing, 16)   // top: below the coin pill and the roster button with a gap; bottom-right rail (heart, 72 x padScale + margin) stays clear
                .onDisappear { GameCare.bagPanel = .zero }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .sheet(isPresented: Binding(get: { bagOpen && !HUDLayout.isPad }, set: { bagOpen = $0 })) {
            BagSheet(care: model.care, who: bagWho ?? model.care.targetJelly, tab: bagTab) { bagOpen = false }
                .presentationDetents(vsc == .compact || HUDLayout.isShortPhone ? [.large] : [.large, .medium])          // a short phone (SE) has no half height: it showed one sliced row
                .padSheetSizing()
                .presentationDragIndicator(.visible)
                .presentationBackground(SK.cream)
        }
        .fullScreenCover(isPresented: Binding(get: { model.care.wallAlbumOpen }, set: { model.care.wallAlbumOpen = $0 })) {          // the album, asked for by the Bag / the Shop / the wall editor: pick a photo to hang
            PhotoAlbumView(close: { model.care.wallAlbumOpen = false }, wall: model.care.wallHangContext(close: { model.care.wallAlbumOpen = false }),
                           openCamera: { model.care.openCameraForFrame() })
        }
        .onChange(of: model.care.wallShopRequest) { _, on in          // the album's "Get a frame": the Shop on the Rooms tab, scrolled to the frames
            guard on else { return }
            model.care.wallShopRequest = false
            if model.care.wallEdit != nil { model.care.finishWallEdit(save: false) }
            ShopTab.pending = .rooms; ShopTab.scrollToFrames = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { withAnimation(.easeInOut(duration: 0.25)) { town = .shop } }
        }
        .task { await GameScreen.runStoreDemo(model: model) }
        .task {          // capture aid (dev arguments only): `-OpenProfile <i> -OpenProfileAfter <seconds>` opens the Profile after a wait (they have gone to sleep by then)
            guard DevArgs.enabled, UserDefaults.standard.object(forKey: "OpenProfile") != nil else { return }
            let after = UserDefaults.standard.integer(forKey: "OpenProfileAfter")
            guard after > 0 else { return }
            try? await Task.sleep(nanoseconds: UInt64(after) * 1_000_000_000)
            town = .condition
        }
        .task {          // capture aid (dev arguments only): `-SelectJelly <id>` picks that Jelmiko like a tap; `-ProfileEntryTap roster|header -ProfileEntryId <id>` presses the new Profile button after `-ProfileEntryAfter` s
            guard DevArgs.enabled else { return }
            let d = UserDefaults.standard
            guard d.object(forKey: "SelectJelly") != nil || d.string(forKey: "ProfileEntryTap") != nil else { return }
            for _ in 0..<600 where LaunchGate.shared.visible { try? await Task.sleep(nanoseconds: 100_000_000) }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if d.object(forKey: "SelectJelly") != nil { model.care.rosterPick(d.integer(forKey: "SelectJelly")) }
            guard let tap = d.string(forKey: "ProfileEntryTap") else { return }
            try? await Task.sleep(nanoseconds: UInt64(max(1, d.double(forKey: "ProfileEntryAfter")) * 1e9))
            openProfile(d.integer(forKey: "ProfileEntryId"))
            _ = tap
        }
        .task { await StoryDev.runIfRequested(care: model.care) }          // `-StoryDump <n>` (dev arguments only): Story/StoryDev.swift
        .task { await WallDemo.run(model: model) }          // capture aids for the wall picture's flow (dev arguments only)
        .task { MicTuning.applyLaunchArguments(); await MicBench.runIfRequested(model: model) }          // `-MicBench N` (dev arguments only): scripted mic presses, one [micbench] line each
        .onChange(of: focus.isActive) { _, on in if on { rosterOpen = false }; updateMessageTop() }
        .onChange(of: rosterOpen) { _, on in model.care.select.sheetOpen = on || bookOpen }
        .onChange(of: model.care.townRequest) { _, _ in                 // voice: "let's race" / "time to train" open the Track for the picked Jelly
            if let s = model.care.townScreen { bookOpen = false; rosterOpen = false; withAnimation(.easeInOut(duration: 0.25)) { town = s } }
        }
        .onAppear { model.care.select.gateDraw = true }
        .task {          // capture aid (dev arguments only): `-ShowMessage "<text>"` posts that line to the message bar 3 s after the room is up ("a | b" = two lines one after the other; "!text" = an important one)
            guard DevArgs.enabled, let raw = UserDefaults.standard.string(forKey: "ShowMessage"), !raw.isEmpty else { return }
            for _ in 0..<300 where LaunchGate.shared.visible { try? await Task.sleep(nanoseconds: 100_000_000) }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            for part in raw.split(separator: "|") {
                let t = part.trimmingCharacters(in: .whitespaces)
                GameMessageCenter.shared.post(t.hasPrefix("!") ? String(t.dropFirst()) : t, priority: t.hasPrefix("!") ? .important : .normal, identifier: "dev-message", sticky: true)          // (sticky: stays up for the screenshot)
            }
        }
        .task {          // capture aid (dev arguments only): `-TipShow <id>` opens that card's screen from the room (the rest open from -StoreOpen / -LobbyAuto / -GameAction clean / -StartPark / -StartCamp)
            guard DevArgs.enabled, let id = TipBook.launchOverrides().show else { return }
            for _ in 0..<300 where LaunchGate.shared.visible { try? await Task.sleep(nanoseconds: 100_000_000) }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            withAnimation(CareMenu.spring) {
                switch id {
                case "feed": menuOpen = true; openPicker = .food
                case "play": menuOpen = true; openPicker = .toy
                case "book": bookOpen = true
                case "dress": bagTab = .wear; bagWho = 0; bagOpen = true
                case "spring": StartFlow.shared.openAdoption()
                case "clean": model.care.bath.grime.dirt = 0.5; model.care.clean()
                default: break
                }
            }
            TipBook.shared.request(id)
        }
        .onAppear {          // first-time tips: the game's state for the suppression, the heads for the keep-off check, the dev launch arguments (TipsReset / TipShow)
            let care = model.care
            TipWindowHost.care = care
            GameMessageHost.install()          // the one message bar's window (top left, under the top-left control)
            TipBook.shared.context = { [weak care] in care.map { TipContext.live($0) } ?? TipContext() }
            TipBook.shared.applyLaunchOverrides()
        }
        .task { await GameScreen.runDebugScript(model: model, open: $menuOpen, roster: $rosterOpen, picker: $openPicker, book: $bookOpen, goOut: $town) }   // on the root: the HUD's pieces come and go with focus mode
        #if DEBUG
        .fullScreenCover(isPresented: $showStudio, onDismiss: { model.paused = false }) {
            ZStack(alignment: .topTrailing) {
                StudioHost()
                GameCircleButton(systemName: "xmark", label: "Close studio") { showStudio = false }
                    .accessibilityIdentifier("studio-close")
                    .padding(.trailing, 16)
                    .padding(.top, 8)
            }
        }
        #endif
    }

    /// The Sound and the Siri & Lock Screen panels (top left; `homePanelSlot` places them, on iPad at iPad size).
    @ViewBuilder private var homePanels: some View {
        if soundOpen {
            SoundSettingsPanel(hub: AudioHub.shared, goShop: {
                ShopTab.pending = .tricks
                withAnimation(CareMenu.spring) { soundOpen = false }
                withAnimation(.easeInOut(duration: 0.25)) { town = .shop }
            }, openExtras: { withAnimation(CareMenu.spring) { soundOpen = false; extrasOpen = true } }, phoneSized: HUDLayout.isPad) { withAnimation(CareMenu.spring) { soundOpen = false } }
                .homePanelSlot()
                .transition(.scale(scale: 0.8, anchor: .topLeading).combined(with: .opacity))
        }
        if extrasOpen {
            AppleExtrasPanel(live: LiveActivities.shared) { withAnimation(CareMenu.spring) { extrasOpen = false } }
                .homePanelSlot()
                .transition(.scale(scale: 0.8, anchor: .topLeading).combined(with: .opacity))
        }
    }

    /// Bottom-right care menu: one round button that expands upward into Feed / Drink / Come here.
    /// The Profile from the room (the roster card or the name header): the Town flow's Profile screen on that Jelmiko, with no selection change and nobody called.
    private func openProfile(_ id: Int) {
        guard town == nil, let id = model.care.profileEntryTarget(id) else { return }
        profileWho = id; rosterOpen = false
        model.care.select.sheetOpen = false
        withAnimation(.easeInOut(duration: 0.25)) { town = .condition }
    }

    private func careSlot(padScale: CGFloat, hudWidth: CGFloat) -> some View {
        CareMenu(open: $menuOpen, care: model.care, openPicker: $openPicker,
                 openBag: { tab, who in bagTab = tab; bagWho = who; bagOpen = true },
                 openTown: { t, who in withAnimation(.easeInOut(duration: 0.25)) { town = t }; model.care.select.sheetOpen = false },
                 openProfile: { id in openProfile(id) },
                 windowWidth: hudWidth, padScale: padScale)
        .padding(.trailing, 4)

    }

    /// Harmless launch args for captures: -GameAction feed|feed:pizza|water|drink:soda|call|callall|callids:1,2|wave (after 4 s), -GameScript 1 (timed demo of everything).
    @MainActor static func runDebugScript(model: MelonModel, open: Binding<Bool>, roster: Binding<Bool>, picker: Binding<ConsumableKind?>, book: Binding<Bool> = .constant(false), goOut: Binding<TownScreen?> = .constant(nil)) async {
        guard DevArgs.enabled else { return }          // capture aids only: never in an App Store archive (they can grant Drops / the wardrobe)
        let d = UserDefaults.standard
        let care = model.care
        if d.string(forKey: "ContactDemo") != nil || d.string(forKey: "ContactCam") != nil || d.object(forKey: "LegsCam") != nil { Task { @MainActor in await ContactDemo.run(care: care) } }          // capture aid, see Melon/ContactDemo.swift
        func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
        func idleWait() async {
            await sleep(1.5)
            for _ in 0..<80 where care.bowlOut || care.busy { await sleep(0.5) }
        }
        func choose(_ f: () -> Void) async {
            withAnimation(CareMenu.spring) { open.wrappedValue = true }
            await sleep(1.4)
            f()
            withAnimation(CareMenu.spring) { open.wrappedValue = false }
        }
        // capture aid (move-mix round 3): -PlaceSoccer 1 puts a soccer ball in the room, 2 also the mini goal (what the Jelmiko do by themselves with them)
        if d.integer(forKey: "PlaceSoccer") > 0 {
            for _ in 0..<400 where LaunchGate.shared.visible || care.playJellies().isEmpty { await sleep(0.1) }
            await sleep(2.5)
            var kinds: [DecorKind] = [.soccerball]
            if d.integer(forKey: "PlaceSoccer") >= 2 { kinds.append(.minigoal) }
            let atXZ = (d.string(forKey: "PlaceSoccerAt") ?? "").split(separator: ",").compactMap { Float($0.trimmingCharacters(in: .whitespaces)) }          // (soccer-room-r1: -PlaceSoccerAt "x,z" puts the ball at that open-floor spot, after the launch job is over)
            if atXZ.count == 2 { await sleep(15) }
            for k in kinds where !care.store.placedDecor.contains(where: { $0.kind == k }) {
                care.store.grant(k.storeID)
                if let p = care.store.place(k.storeID, dev: true), k == .soccerball, atXZ.count == 2 { care.store.move(p.uid, to: SIMD2(atXZ[0], atXZ[1])) }
            }
            care.syncDecor()
            NSLog("[placesoccer] placed %@", "\(care.store.placedDecor.map { "\($0.kind.rawValue)@\($0.x),\($0.z)" })")
        }
        // capture aid (toy-audit-r1): -PlaceToys "drum,blocks,..." grants and places the named toys (DecorKind raw values) in that order; logs what stood there before and where each went
        if let list = d.string(forKey: "PlaceToys"), !list.isEmpty {
            for _ in 0..<400 where LaunchGate.shared.visible || care.playJellies().isEmpty { await sleep(0.1) }
            await sleep(2.5)
            NSLog("[placetoys] before %@", "\(care.store.placedDecor.map { "\($0.kind.rawValue)@\($0.x),\($0.z)" })")
            for name in list.split(separator: list.contains(";") ? ";" : ",") {          // (toy-sweep-r1: ";" between toys lets "kind@x,z" carry its comma)
                // "kind" or "kind@x,z" (the second puts it there when the spot is valid)
                let parts = name.split(separator: "@"); let nm = parts[0].trimmingCharacters(in: .whitespaces)
                guard let k = DecorKind(rawValue: nm) else { NSLog("[placetoys] unknown %@", String(name)); continue }
                if !care.store.placedDecor.contains(where: { $0.kind == k }) {
                    care.store.grant(k.storeID)
                    if let p = care.store.place(k.storeID), parts.count > 1 {
                        let xz = parts[1].split(separator: ",").compactMap { Float($0) }
                        if xz.count == 2 { NSLog("[placetoys] move %@ %@", nm, care.store.move(p.uid, to: SIMD2(xz[0], xz[1])) ? "ok" : "REFUSED") }
                    }
                }
            }
            care.syncDecor()
            NSLog("[placetoys] placed %@", "\(care.store.placedDecor.map { "\($0.kind.rawValue)#\($0.uid)@\($0.x),\($0.z)" })")
            // capture aid (toy-sweep-r1): -ToyKick "<kind>" -ToyKickAfter <s>: the Jelmiko nearest the toy goes and plays with it (kick / boop), as a voice command would
            if let nm = d.string(forKey: "ToyKick"), let k = DecorKind(rawValue: nm), let move = k.activeInteraction {
                await sleep(d.double(forKey: "ToyKickAfter") > 0 ? d.double(forKey: "ToyKickAfter") : 3)
                if let uid = care.store.placedDecor.first(where: { $0.kind == k })?.uid, let at = DecorField.shared.foot(uid).map({ DecorField.shared.position($0) }) {
                    let a = care.raceBook.actors.compactMap { a in a.brain.map { (a, $0) } }.min { simd_distance($0.1.position, at) < simd_distance($1.1.position, at) }
                    if let (act, b) = a { NSLog("[placetoys] kick %@ %@", nm, b.startCommandedDecor(move, only: k, act.sim, act.skinner) ? "ok" : "REFUSED") }
                    if DevArgs.enabled, UserDefaults.standard.bool(forKey: "EmoteLog"), let foot = DecorField.shared.foot(uid) {          // (toy-fix-r1: where every body stands against the piece's footprint edge, every 0.5 s for 30 s)
                        for k in 0..<60 {
                            await sleep(0.5)
                            for x in care.raceBook.actors.compactMap({ $0.brain }) { NSLog("[toybody] k=%d id=%d species=%d pos=%.2f,%.2f edgeDist=%.2f", k, x.steerID, x.species, x.position.x, x.position.y, foot.distance(x.position)) }
                        }
                    }
                }
            }
            // capture aid (toy-sweep-r1): -ToyPutAway "<kind>" -ToyPutAwayAfter <seconds>: the double tap's put-away (the same call the gesture makes) on that toy after the delay
            if let nm = d.string(forKey: "ToyPutAway"), let k = DecorKind(rawValue: nm) {
                await sleep(d.double(forKey: "ToyPutAwayAfter") > 0 ? d.double(forKey: "ToyPutAwayAfter") : 8)
                if let uid = care.store.placedDecor.first(where: { $0.kind == k })?.uid { NSLog("[placetoys] put away %@ %@", nm, care.putAwayToyByDoubleTap(uid) ? "ok" : "REFUSED") }
            }
        }
        // capture aid: -PlayDemo 1 (grant the balls, open Play mode and flick at the middle Jelbie over and over) | 2 (the toy picker, toys owned) | 3 (the picker, nothing owned) | 4 (Play mode, no auto flick)
        if d.integer(forKey: "PlayDemo") > 0 {
            for _ in 0..<400 where LaunchGate.shared.visible || care.playJellies().isEmpty { await sleep(0.1) }
            await sleep(2.5)
            let mode = d.integer(forKey: "PlayDemo")
            if mode == 2, d.integer(forKey: "PlayDemoToys") > 0 {          // (toy-fix-r1: `-PlayDemoToys n` owns only the first n toys of the picker: ball, soccer ball, net, beach ball, hacky sack, wand)
                let ids: [String] = [DecorKind.ball.storeID, DecorKind.soccerball.storeID, DecorKind.minigoal.storeID, DecorKind.beachball.storeID, DecorKind.footbag.storeID, "toy-bubbleWand"]
                for (i, id) in ids.enumerated() {          // (exactly the first n: a save from an earlier launch keeps its counts, so the others are taken away)
                    if i < d.integer(forKey: "PlayDemoToys") { if care.store.count(id) < 1 { care.store.grant(id) } }
                    else if care.store.count(id) > 0 { care.store.saved.counts[id] = nil; care.store.save() }
                }
            } else if mode != 3 { for k in (mode == 5 ? [DecorKind.ball, .soccerball] : [DecorKind.ball, .soccerball, .beachball]) { care.store.grant(k.storeID) }; if mode == 2 { care.store.grant("toy-bubbleWand") } }          // (-PlayDemo 5: only the bouncy and soccer balls, so the picker shows the Soccer net card without scrolling)
            if mode >= 2, mode <= 3 || mode == 5 {
                withAnimation(CareMenu.spring) { open.wrappedValue = true; picker.wrappedValue = .toy }
            } else {
                func ballKind(_ k: String?) -> DecorKind? { switch k ?? "" { case "soccer": return .soccerball; case "beach": return .beachball; case "ball": return .ball; default: return nil } }
                // -PlayDemoNext soccer|beach|ball: after the first game is closed (-PlayDemoEnd 1) a second ball game in the same launch (capture aid: the second game's numbers must equal a fresh launch's)
                var games: [DecorKind] = [ballKind(d.string(forKey: "PlayDemoBall")) ?? .ball]
                if let n = ballKind(d.string(forKey: "PlayDemoNext")) { games.append(n) }
                for (gi, kind) in games.enumerated() {
                if gi > 0 { await sleep(3) }
                NSLog("[playtoss] demo game %d %@", gi, "\(kind)")
                care.beginPlay(ball: kind, net: gi == 0 && d.integer(forKey: "PlayDemoNet") != 0)          // (-PlayDemoNet 1: with the soccer net)
                for _ in 0..<100 where care.play.camBlend < 0.95 { await sleep(0.1) }
                await sleep(1.5)
                #if targetEnvironment(simulator)
                if d.integer(forKey: "PlayNetShots") != 0 || d.string(forKey: "PlayNetOnly") != nil {
                    let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
                    let decorJSON = { String(decoding: (try? enc.encode(care.store.placedDecor)) ?? Data(), as: UTF8.self) }
                    NSLog("[playnet] store decor before Done: %@", decorJSON())
                    NSLog("[playnet] field minigoals during Play: %@", DecorField.shared.kinds(.minigoal).map { "uid\($0.uid)@\($0.centre.x),\($0.centre.y)" }.joined(separator: " "))
                    await care.play.runNetShots(runs: max(d.integer(forKey: "PlayNetShots"), 1), only: d.string(forKey: "PlayNetOnly"))
                    if d.integer(forKey: "PlayDemoEnd") != 0 {
                        await sleep(3); care.endPlay(); await sleep(0.3)
                        NSLog("[playnet] store decor after Done: %@", decorJSON())
                        await sleep(1.7)
                        NSLog("[playnet] after Done: net pieces %d, minigoals: %@", DecorField.shared.feet.filter { $0.uid == PlayNetTuning.uid }.count, DecorField.shared.kinds(.minigoal).map { "uid\($0.uid)@\($0.centre.x),\($0.centre.y)" }.joined(separator: " "))
                    }
                }          // (capture aid: the play net's fixed shots, Play/PlayNetShots.swift)
                #endif
                if mode == 1 {
                    let speed = d.double(forKey: "PlayDemoSpeed") > 0 ? d.double(forKey: "PlayDemoSpeed") : 1.8
                    for round in 0..<max(d.integer(forKey: "PlayDemoRounds"), 1) where care.play.active {
                        let sz = care.play.viewSize
                        // alternate the aim a little: the middle, then a bit to either side
                        let dx: CGFloat = [0, -0.18, 0.2, 0.05][round % 4] * sz.width
                        NSLog("[playtoss] demo throw %d", round)
                        var vel = CGVector(dx: dx * 2, dy: -sz.height * speed)
                        // capture aid (play-spread-r1): -PlayDemoAim 1 = the flick is aimed at one Jelmiko's head, picked by (round, seed), like a real player's: the same picks in the base and the candidate
                        if d.integer(forKey: "PlayDemoAim") != 0 {
                            let line = care.play.jellies.filter { !$0.free }
                            if !line.isEmpty {
                                let h = UInt64(truncatingIfNeeded: round &+ 1) &* 0x9E3779B97F4A7C15 &+ UInt64(truncatingIfNeeded: d.integer(forKey: "PlayDemoSeed")) &* 0xBF58476D1CE4E5B9
                                let who = line[Int((h >> 33) % UInt64(line.count))]
                                if let head = GameCamera.screenPoint(floor: who.pos, y: who.headTop, size: sz) {
                                    let from = CGPoint(x: sz.width * 0.5, y: sz.height * 0.83)
                                    let ddx = head.x - from.x, ddy = head.y - from.y, L = hypot(ddx, ddy)
                                    if L > 20 { let spd = (L / sz.height) / CGFloat(TossAim.reach); vel = CGVector(dx: ddx / L * spd * sz.height, dy: ddy / L * spd * sz.height) }
                                }
                                NSLog("[playtoss] demo aim at %d", who.id)
                            }
                        }
                        care.play.flick(from: CGPoint(x: sz.width * 0.5, y: sz.height * 0.83), velocity: vel)
                        var waited = 0.0
                        // capture aid (play-ball-s3): -PlayDemoRecall 1 presses "Pass it back" 0.3 to 2.0 s after the Jelmiko start keeping the ball
                        var keptFor = 0.0, recalled = false
                        let recallAfter = 0.3 + 1.7 * Double((round &* 7919 &+ 13) % 100) / 100
                        while care.play.phase != .inHand, waited < 45 {
                            await sleep(0.1); waited += 0.1
                            if d.integer(forKey: "PlayDemoRecall") != 0, !recalled, care.play.keeping { keptFor += 0.1; if keptFor >= recallAfter { recalled = true; care.play.recall() } }
                        }
                        NSLog("[playtoss] demo round %d done rally %d nudges %d headers %d t %.1f", round, care.play.rally, care.play.nudges, care.play.headers, waited)
                        await sleep(1.8)
                    }
                    if d.integer(forKey: "PlayDemoEnd") != 0 || gi < games.count - 1 { await sleep(3); NSLog("[playtoss] demo: Done"); care.endPlay() }          // (capture aid: -PlayDemoEnd 1 puts the ball away after the rounds, to log the room's walls and floor after play)
                }
                }
            }
        }
        // capture aid: -SeedFriends N makes the first N visitors friends of the Jelbies (a mix of levels; with -SeedDupSave 1 the save is written with doubled / reserved names BEFORE the book loads, see ParkBook.init), -InviteGuest asks one over,
        // -OpenTown friends|town opens that Town screen once the room is up (the Friends page / the Groomer tile)
        if d.integer(forKey: "SeedFriends") > 0 {
            for _ in 0..<300 where LaunchGate.shared.visible { await sleep(0.1) }
            let n = max(care.jellyCount, 1)
            for vid in 0..<min(d.integer(forKey: "SeedFriends"), 12) {
                care.parkBook.markSeen([vid], at: Date().timeIntervalSince1970)
                for k in 0..<n {
                    guard let c = care.jelly(k)?.character else { continue }
                    let pts: Float = k == vid % n ? 100 : [50, 25, 0][(vid + k) % 3]
                    _ = care.parkBook.add(points: pts, visitor: vid, character: c)
                }
            }
        }
        if let t = d.string(forKey: "OpenTown") {
            for _ in 0..<300 where LaunchGate.shared.visible { await sleep(0.1) }
            await sleep(d.integer(forKey: "InviteGuest") > 0 ? 6 : 3)
            care.requestTown(t == "friends" ? .friends : .town)
        }
        // capture aid: -InviteGuest <n> asks visitor n-1 over (a Friend of everybody) 3 s after the room is on screen: the arrival moment (Park/GuestArrival.swift) follows the knock
        if d.integer(forKey: "InviteGuest") > 0 {
            for _ in 0..<300 where LaunchGate.shared.visible { await sleep(0.1) }
            await sleep(3)
            let vid = d.integer(forKey: "InviteGuest") - 1
            care.parkBook.markSeen([vid], at: Date().timeIntervalSince1970)
            // best-friend-r1 capture aid: -BestFriend <visitor>:<slot> makes him Best friend of that one Jelmiko only (not everybody's); -InviteKind sleepover asks him for a sleepover
            if d.string(forKey: "BestFriend") != nil { care.devSeedBestFriend() }
            else { for k in 0..<max(care.jellyCount, 1) { if let c = care.jelly(k)?.character { _ = care.parkBook.add(points: 100, visitor: vid, character: c) } } }
            NSLog("[arrival] invite")
            // capture aid: -InviteVia park asks him from the park (then goes home 2 s later, the way the player does): the line must still be on the bar at home
            if d.string(forKey: "InviteVia") == "park" {
                care.requestPark(); if care.park.picking { care.startPark() }
                for _ in 0..<300 where care.park.phase != .playing { await sleep(0.1) }
                await sleep(2)
            }
            if d.string(forKey: "InviteVia") == "friends" { care.requestTown(.friends); await sleep(3) }          // the Town's Friends page: the invite is made with the page up and the page is closed 1 s later (what its buttons do: goHome)
            care.inviteFriend(vid, kind: d.string(forKey: "InviteKind") == "sleepover" ? .sleepover : .playDate)
            if d.string(forKey: "InviteVia") == "friends" { await sleep(1); TutorialSignals.shared.closeTown &+= 1 }
            if d.string(forKey: "InviteVia") == "park" { await sleep(1); NSLog("[arrival] park goHome"); care.park.goHome() }
            // capture aid: -GuestGoodbye <seconds> ends the visit that long after the invitation (the run-out through the left edge)
            if d.integer(forKey: "GuestGoodbye") > 0 {
                await sleep(Double(d.integer(forKey: "GuestGoodbye")))
                NSLog("[arrival] goodbye")
                care.guestSayGoodbye()
            }
        }
        // capture aid: -NeedsDemo bubble (the bubble pops, its tap opens Feed, he eats, it poofs) | roster (open it, tap Bob's card)
        if let demo = d.string(forKey: "NeedsDemo") {
            if demo == "bubble" {
                for _ in 0..<200 where care.bubbleNeed == nil { await sleep(0.1) }
                await sleep(3)
                if let a = care.tapBubble(), a == .feed {
                    withAnimation(CareMenu.spring) { open.wrappedValue = true; picker.wrappedValue = .food }
                    await sleep(1.8)
                    care.feed("berries")
                    withAnimation(CareMenu.spring) { open.wrappedValue = false }
                }
            } else {
                await sleep(3)
                withAnimation(CareMenu.spring) { roster.wrappedValue = true }
                await sleep(3)
                withAnimation(CareMenu.spring) { roster.wrappedValue = false }
                care.rosterPick(0)
            }
        }
        // capture aid: -FocusGroupDemo 1 calls everyone (the pair / trio close-up) after 4 s and stays there
        if d.integer(forKey: "FocusGroupDemo") > 0 {
            await sleep(4)
            if care.jellies.count > 1 { care.comeHereEveryone() } else { care.call() }          // (one Jelmiko: the single close-up)
            for _ in 0..<1200 where !care.focus.isFocused { await sleep(0.1) }
            NSLog("[hudfix] group focused: %@", String(describing: care.focus.phase))
        }
        // perf capture aid: -FocusCycles <n> enters focus (call) and lets Bob go n times (3 s each way); logs show GPU time / memory per cycle
        if d.integer(forKey: "FocusCycles") > 0 {
            await sleep(4)
            for i in 1...d.integer(forKey: "FocusCycles") {
                NSLog("[melon] focus cycle %d: enter", i)
                care.call()
                for _ in 0..<100 where !care.focus.isFocused { await sleep(0.1) }
                await sleep(3)
                NSLog("[melon] focus cycle %d: release", i)
                withAnimation(CareMenu.spring) { care.release() }
                await sleep(3)
            }
        }
        // capture aid: -RaceStart 1 sends Jelly 0 (or -RaceJelly n) to the track as soon as the room is up; -RaceSeed n, -RaceAuto <taps/s> (the player's buttons tapped for him)
        if d.integer(forKey: "RaceStart") != 0 {
            let who = d.object(forKey: "RaceJelly") != nil ? d.integer(forKey: "RaceJelly") : 0
            NSLog("[melon] capture aid: -RaceStart waiting for the room")
            for _ in 0..<1200 where !care.canRace(jelly: who) || care.raceBook.actors.isEmpty { await sleep(0.1) }          // (up to 2 min: a cold launch on a busy simulator needs 30 s before the first frame)
            await sleep(d.double(forKey: "RaceStartDelay") > 0 ? d.double(forKey: "RaceStartDelay") : 1.5)
            if let why = care.raceBlocker(jelly: who) { NSLog("[melon] capture aid: -RaceStart blocked: %@", why) }
            care.startRace(jelly: who)
        }
        // capture aid: -ShowStart 1 sends Jelly 0 (or -RaceJelly n) to the Jelly Show at the chosen rank (-ShowRank) as soon as the room is up; -ShowAuto 1 plays it
        // for him (dress, dance, tricks, results); -ShowSeed n, -ShowDay yyyymmdd.
        if d.integer(forKey: "ShowStart") != 0 {
            let who = d.object(forKey: "RaceJelly") != nil ? d.integer(forKey: "RaceJelly") : 0
            for _ in 0..<100 where !care.canShow(jelly: who) || care.raceBook.actors.isEmpty { await sleep(0.1) }
            await sleep(d.double(forKey: "RaceStartDelay") > 0 ? d.double(forKey: "RaceStartDelay") : 1.5)
            // capture aid: -ShowDress "partyHat,glitterShoes" is what Dress up does in the Studio: the everyday outfit is remembered, then the contestant is dressed in exactly these looks
            if let list = d.string(forKey: "ShowDress") {
                care.showWardrobeReady(who)
                for sl in WearSlot.allCases { care.store.takeOff(sl, from: who) }
                for n in list.split(separator: ",") { if let l = WearLook(rawValue: String(n)) { if !care.store.ownsLook(l) { care.store.grant(StoreCatalog.item(wearing: l)?.id ?? "") }; _ = care.store.wear(l, on: who) } }
            }
            care.startShow(jelly: who)
        }
        // capture aid: -WearToggle <look> -WearToggleAt <on>,<off> puts that look on Jelly 0 (as the Dress up sheet does) <on> seconds after launch and takes it off again <off> seconds after launch
        if let name = d.string(forKey: "WearToggle"), let look = WearLook(rawValue: name), let at = d.string(forKey: "WearToggleAt")?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 {
            let care = model.care
            care.store.grant(StoreCatalog.item(wearing: look)?.id ?? "")
            Task { @MainActor in
                await sleep(at[0]); _ = care.store.wear(look, on: 0)
                await sleep(max(0, at[1] - at[0])); care.store.takeOff(look.slot, from: 0)
            }
        }
        // capture aid: -StudioAfter <seconds> opens the Studio (the Jelly Show lobby) that long after launch, so a picture is taken after whatever -GameAction / -BlobGameDemo did first
        if d.double(forKey: "StudioAfter") > 0 {
            await sleep(d.double(forKey: "StudioAfter"))
            care.requestTown(.studio)
        }
        // capture aid: -ToyAudit 1 (needs -InviteGuest): once the friend is in the room, takes every play toy out in turn through its real picker entry and logs [toyaudit] lines (who is in the game, whether it started)
        if d.integer(forKey: "ToyAudit") != 0 {
            for _ in 0..<1200 where !(care.guestBook.phase == .here && !care.guestMovingIn) { await sleep(0.1) }
            await sleep(4)
            for k in BallToy.kinds { care.store.grant(k.storeID) }; care.store.grant(DecorKind.minigoal.storeID); care.store.grant("toy-bubbleWand")
            for t in PlayToyRegistry.offered(book: care.store) {
                let before = care.canPlay
                t.activate(care: care)
                await sleep(0.5)
                NSLog("[toyaudit] %@ canPlayBefore=%d playActive=%d wandActive=%d inGame=%@ guestPhase=%@", t.toyID, before ? 1 : 0, care.play.active ? 1 : 0, BubbleWand.shared.active ? 1 : 0, care.playJellies().map { "\($0.id)\($0.free ? "g" : "")" }.joined(separator: ","), String(describing: care.guestBook.phase))
                if BubbleWand.shared.active {          // (the wand: a blow for 12 s, then who chased / popped: the friend's slot is the highest id)
                    BubbleWand.shared.burst(seconds: 12); await sleep(13)
                    NSLog("[toyaudit] wand chases %@ pops %@ hops %@", String(describing: BubbleWand.shared.chasesByJelly), String(describing: BubbleWand.shared.popsByJelly), String(describing: BubbleWand.shared.hopsByJelly))
                }
                await sleep(3)
                if BubbleWand.shared.active { BubbleWand.shared.stop() } else if care.play.active { care.endPlay() }
                await sleep(1)
            }
            NSLog("[toyaudit] done")
        }
        // capture aid: -BubbleDemo 1 takes the bubble wand out and plays a simulated blow (pulses); 2 blows without pause (Toys/BubbleWand.swift)
        if d.integer(forKey: "BubbleDemo") != 0 {
            await sleep(d.double(forKey: "BubbleDelay") > 0 ? d.double(forKey: "BubbleDelay") : 3)
            BubbleWand.shared.startDemo(mode: d.integer(forKey: "BubbleDemo"), care: care)
        }
        // capture aid: -EarsDemo on|hearing:<kind>|denied|paused shows the ear button's state (no engine), and after -EarsDelay s (default 4) plays
        // the reaction: -EarsEvent clap|double|dance|whistle|bark|laugh|meow|bang (dance = 110 BPM from then on)
        if d.string(forKey: "EarsDemo") != nil {
            let spec = d.string(forKey: "EarsDemo") ?? ""
            let event = d.string(forKey: "EarsEvent")
            await sleep(d.double(forKey: "EarsDelay") > 0 ? d.double(forKey: "EarsDelay") : 4)
            if spec.hasPrefix("hearing:"), let k = EarKind(rawValue: String(spec.dropFirst(8))) { Ears.shared.showHearing(k, seconds: 30) }
            switch event {
            case "clap": Ears.shared.inject(.heard(.clap)); Ears.shared.showHearing(.clap, seconds: 30)
            case "double": Ears.shared.inject(.doubleClap); Ears.shared.showHearing(.clap, seconds: 30)
            case "dance":
                let base = CACurrentMediaTime()
                let demoBpm: Float = d.double(forKey: "EarsBpm") > 0 ? Float(d.double(forKey: "EarsBpm")) : 110          // (`-EarsBpm 150`: the injected beat's tempo, a capture aid for the fast-song steps)
                Ears.shared.inject(.musicStarted(EarBeat(bpm: demoBpm, anchor: base, strength: 3))); Ears.shared.showHearing(.music, seconds: 120)
                // -EarsJitter 1: a fresh estimate every 0.5 s like the tracker sends, with a wrong half-beat one now and then (the sway must not pop); -EarsStopAfter s: the music ends
                let jitter = d.bool(forKey: "EarsJitter"), stopAfter = d.double(forKey: "EarsStopAfter")
                if jitter || stopAfter > 0 {
                    Task { @MainActor in
                        var k = 0
                        while true {
                            try? await Task.sleep(nanoseconds: 500_000_000); k += 1
                            if stopAfter > 0, Double(k) * 0.5 >= stopAfter { Ears.shared.inject(.musicStopped); break }
                            if jitter { Ears.shared.inject(.musicBeat(EarBeat(bpm: demoBpm, anchor: base + (k % 7 == 0 ? 60.0 / Double(demoBpm) / 2 : 0), strength: 3))) }
                            if k > 2000 { break }
                        }
                    }
                }
            case "file":
                // -EarsEvent file -EarsFile <raw float32 mono 44.1 kHz> -EarsLoopSeconds <loop length>: REAL music through the real analysis (EarsPipeline: DSP and the beat
                // tracker, no injected beats), fed in real time; its events go to Music Ears as the mic's would. Dev arguments only (a capture aid).
                if DevArgs.enabled, let path = d.string(forKey: "EarsFile"), let data = FileManager.default.contents(atPath: path) {
                    let loopSeconds = d.double(forKey: "EarsLoopSeconds"), stopAfter = d.double(forKey: "EarsStopAfter")
                    let sr = 44100.0
                    let all = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
                    let loopN = loopSeconds > 0 ? min(all.count, Int(loopSeconds * sr)) : all.count
                    if let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr, channels: 1, interleaved: false), loopN > 0 {
                        let pipe = EarsPipeline(format: fmt, classify: false)
                        let t0 = CACurrentMediaTime()
                        NSLog("[ears] FEED t0=%.4f loop=%.5f s file=%@", t0, Double(loopN) / sr, (path as NSString).lastPathComponent)
                        Task { @MainActor in
                            var fed = 0
                            while true {
                                try? await Task.sleep(nanoseconds: 40_000_000)
                                let t = CACurrentMediaTime() - t0
                                if stopAfter > 0, t >= stopAfter { Ears.shared.inject(.musicStopped); NSLog("[ears] FEED stop t=%.4f", CACurrentMediaTime()); break }
                                let want = Int(t * sr)
                                if want > fed {
                                    var chunk = [Float](); chunk.reserveCapacity(want - fed)
                                    for i in fed..<want { chunk.append(all[i % loopN]) }
                                    let hostStart = t0 + Double(fed) / sr
                                    pipe.queue.async { pipe.feed(chunk, hostStart: hostStart) }
                                    fed = want
                                }
                                pipe.queue.sync {}
                                for e in pipe.drain().events { Ears.shared.inject(e); if EarsReactor.stepLog { NSLog("[ears] FEED event %@", String(describing: e)) } }
                                Ears.shared.showHearing(.music, seconds: 5)
                            }
                        }
                    }
                }
            case "whistle": Ears.shared.inject(.heard(.whistle)); Ears.shared.showHearing(.whistle, seconds: 30)
            case "bark": Ears.shared.inject(.heard(.dogBark)); Ears.shared.showHearing(.dogBark, seconds: 30)
            case "laugh": Ears.shared.inject(.heard(.laugh)); Ears.shared.showHearing(.laugh, seconds: 30)
            case "meow": Ears.shared.inject(.heard(.catMeow)); Ears.shared.showHearing(.catMeow, seconds: 30)
            case "bang": Ears.shared.inject(.bang(level: 0.6)); Ears.shared.showHearing(.loudBang, seconds: 30)
            default: break
            }
        }
        // capture aids for the HUD: -HUDHighlight n (tap Jelbie n after 4 s), -HUDMenu open (the main control unfolds after 5 s), -HUDGoOut open,
        // -HUDFrontPark left|right|centre (Jelly 0 walks to the front corner; use with -BlobNoWander 1), -HUDSleepDemo n (Jelbie n sleeps, 500 s hold)
        if d.object(forKey: "HUDSleepDemo") != nil {
            let n = d.integer(forKey: "HUDSleepDemo")
            await sleep(2.5)
            if care.raceBook.actors.indices.contains(n), let b = care.raceBook.actors[n].brain {
                b.idleForced = true; _ = b.idleStart(.sleep, care.raceBook.actors[n].sim); b.sleep.hold = 500;
            }
        }
        if let side = d.string(forKey: "HUDFrontPark") {
            await sleep(3)
            if let rf = GameCamera.roamFloor {
                let c = rf.extremeCorners
                let spot: SIMD2<Float> = side == "left" ? (c.first ?? SIMD2(0, rf.maxZ)) : side == "right" ? (c.count > 1 ? c[1] : SIMD2(0, rf.maxZ)) : SIMD2(0, rf.maxZ)
                care.selectBrain(0)?.requestNow(.goTo(spot))
            }
        }
        if d.object(forKey: "HUDHighlight") != nil {
            await sleep(4)
            care.tapJelly(d.integer(forKey: "HUDHighlight"))
        }
        // capture aid: -CareMenuTour <file> waits for that file, then walks the group care menu the way a player does: open, Feed options, Drink options, Play options, close.
        // The host clock of each step goes to <file>.tour (the options open through the same picker state the rows use).
        if let go = d.string(forKey: "CareMenuTour") {
            for _ in 0..<1200 where !FileManager.default.fileExists(atPath: go) { await sleep(0.1) }
            func mark(_ what: String) {
                let line = "\(what) \(Date().timeIntervalSince1970)\n"
                if let h = FileHandle(forWritingAtPath: go + ".tour") ?? { FileManager.default.createFile(atPath: go + ".tour", contents: nil); return FileHandle(forWritingAtPath: go + ".tour") }() {
                    h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
                }
            }
            for _ in 0..<2 {
                mark("open"); withAnimation(CareMenu.spring) { open.wrappedValue = true }; await sleep(2)
                for (name, k) in [("feed", ConsumableKind.food), ("drink", .drink), ("play", .toy)] {
                    mark(name); picker.wrappedValue = k; await sleep(2.2)
                }
                mark("close"); withAnimation(CareMenu.spring) { open.wrappedValue = false }; await sleep(2.5)
            }
            mark("end")
        }
        if d.string(forKey: "HUDMenu") == "open" {
            await sleep(5)
            withAnimation(CareMenu.spring) { open.wrappedValue = true }
        }
        // capture aid: -MenuQuickGo <file> waits for that file, then opens the care menu, closes it and re-opens it 0.12 s / 0.25 s into the fold (the
        // host clock of each step goes to <file>.quick)
        if let go = d.string(forKey: "MenuQuickGo") {
            for _ in 0..<1200 where !FileManager.default.fileExists(atPath: go) { await sleep(0.1) }
            await sleep(6)
            func mark(_ what: String) {
                let line = "\(what) \(Date().timeIntervalSince1970)\n"
                if let h = FileHandle(forWritingAtPath: go + ".quick") ?? { FileManager.default.createFile(atPath: go + ".quick", contents: nil); return FileHandle(forWritingAtPath: go + ".quick") }() {
                    h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
                }
            }
            for gap in [0.12, 0.25] {
                mark("open"); withAnimation(CareMenu.spring) { open.wrappedValue = true }; await sleep(2)
                mark("close"); withAnimation(CareMenu.spring) { open.wrappedValue = false }; await sleep(gap)
                mark("reopen_\(gap)"); withAnimation(CareMenu.spring) { open.wrappedValue = true }; await sleep(2)
                mark("final_close"); withAnimation(CareMenu.spring) { open.wrappedValue = false }; await sleep(2.5)
            }
        }
        if d.string(forKey: "HUDGoOut") == "open" {
            await sleep(5)
            withAnimation(.easeInOut(duration: 0.25)) { goOut.wrappedValue = .town }
        }
        // capture aid: -CafeAuto enter|order|refuse (the café outing after 4 s; latte / latte2 order baby lattes for one / two Jelbies and slower treats for the rest; order picks Pip swirl, Moss pancakes, Lavender sundae; refuse orders with 9 Drops)
        // also: -CafeAuto menu|lounge; -CafeHunger full,hungry,hungry (hunger per Jelbie before the visit); -CafeStamps 7 (the stamp card); -CafePicks swirl,juice,latte (pre-fills the list)
        if let dir = d.string(forKey: "CafeMark") {          // capture aid: -CafeMark <dir> writes menu.ok / eating.ok / lounge.ok once the game has been in that phase long enough (the machine may run slow)
            Task { @MainActor in
                var since: [String: Date] = [:]
                let want: [(CafeTrip.Phase, String, Double)] = [(.menu, "menu", 3), (.eating, "eating", 30), (.lounge, "lounge", 20)]
                for _ in 0..<20_000 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    for (ph, name, secs) in want {
                        if care.cafe.phase == ph {
                            let t0 = since[name] ?? Date(); since[name] = t0
                            if Date().timeIntervalSince(t0) >= secs { FileManager.default.createFile(atPath: dir + "/" + name + ".ok", contents: Data()) }
                        } else { since[name] = nil }
                    }
                }
            }
        }
        if d.string(forKey: "CafeAuto") == nil, let h = d.string(forKey: "CafeHunger") {          // (the Town tile's "Nobody's hungry" capture)
            await sleep(2)
            for (i, w) in h.split(separator: ",").enumerated() where care.jellies.indices.contains(i) { care.needs(for: care.jellies[i].id).set(.hunger, w == "full" ? 0.95 : 0.2) }
        }
        if let m = d.string(forKey: "CafeAuto") {
            await sleep(4)
            if let h = d.string(forKey: "CafeHunger") { for (i, w) in h.split(separator: ",").enumerated() where care.jellies.indices.contains(i) { care.needs(for: care.jellies[i].id).set(.hunger, w == "full" ? 0.95 : 0.2) } }
            if let n = d.string(forKey: "CafeStamps").flatMap(Int.init) { care.cafe.stamps.set(n) }
            NSLog("[cafe-needs] before %@", care.jellies.map { String(format: "%d:h%.3f/t%.3f", $0.id, $0.needs.level(.hunger), $0.needs.level(.thirst)) }.joined(separator: " "))
            care.requestCafe()
            if let n = d.string(forKey: "CafeSkips").flatMap(Int.init) {          // capture aid: skip the café music n times and log each title (proof the playlist cycles)
                for _ in 0..<300 where !care.cafe.menuOpen { await sleep(0.1) }
                NSLog("[cafe-music] start %@", AudioHub.shared.nowPlaying.line)
                for i in 1...max(n, 1) { await sleep(2); AudioHub.shared.skipTrack(); NSLog("[cafe-music] skip %d -> %@", i, AudioHub.shared.nowPlaying.line) }
            }
            if m == "lounge" {
                for _ in 0..<300 where !care.cafe.menuOpen { await sleep(0.1) }
                await sleep(2)
                let ids = care.cafeDinerIDs
                let menu: [CafeTreatID] = [.swirl, .cocoa, .pancakes]
                care.orderCafe(CafeOrder(picks: Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, care.cafeCanEat($0.element) ? menu[$0.offset % 3] : .juice) })))
            }
            if m == "drinks" || m == "mixed" || m == "foodhome" {          // capture aid (cafe-needs-r1): drinks for all / mixed / food for all, then home from the lounge; the needs are logged as [cafe-needs]
                let log = { (tag: String) in NSLog("[cafe-needs] %@ %@", tag, care.jellies.map { String(format: "%d:h%.3f/t%.3f", $0.id, $0.needs.level(.hunger), $0.needs.level(.thirst)) }.joined(separator: " ")) }
                for _ in 0..<300 where !care.cafe.menuOpen { await sleep(0.1) }
                await sleep(2)
                care.bath.wallet.add(100, silent: true)
                let menu: [CafeTreatID] = m == "drinks" ? [.juice, .latte, .cocoa] : m == "mixed" ? [.swirl, .latte, .pancakes] : [.swirl, .pancakes, .sundae]
                care.orderCafe(CafeOrder(picks: Dictionary(uniqueKeysWithValues: care.cafeDinerIDs.enumerated().map { ($0.element, menu[$0.offset % 3]) })))
                for _ in 0..<1200 where care.cafe.phase != .lounge { await sleep(0.1) }
                log("lounge")
                care.cafe.goHome()
                for _ in 0..<300 where care.cafe.phase != .off { await sleep(0.1) }
                log("home")
            }
            if m == "order" || m == "refuse" || m == "latte" || m == "latte2" || m == "latte3" {
                for _ in 0..<300 where !care.cafe.menuOpen { await sleep(0.1) }
                await sleep(2)
                let ids = care.cafeDinerIDs
                if m.hasPrefix("latte") { care.bath.wallet.add(100, silent: true) }          // (latte3: baby lattes for all three, the cafe-straw-r1 capture)
                if m == "refuse" {
                    care.bath.wallet.add(9 - care.bath.wallet.count, silent: true)
                    care.cafe.cardRefusal = care.orderCafe(CafeOrder(picks: Dictionary(uniqueKeysWithValues: ids.map { ($0, CafeTreatID.sundae) })))
                } else {
                    // latte: the first Jelbie gets the baby latte, the others slower treats; latte2: the first two get lattes
                    let menu: [CafeTreatID] = m == "latte" ? [.latte, .sundae, .pancakes] : m == "latte2" ? [.latte, .sundae, .latte] : m == "latte3" ? [.latte, .latte, .latte] : [.swirl, .pancakes, .sundae]
                    care.orderCafe(CafeOrder(picks: Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, menu[$0.offset % 3]) })))
                }
            }
        }
        // capture aid: -MealAuto <store food id> (e.g. taco, donut) after 5 s: the bag gets 3, hunger is set to 0.7 / 0.1 / 0.3 (so the pieces eaten differ) and a group meal is fed
        // (2026-11-17 feeding survey: `water` / `soda` are free drinks, not store items: they go through the Drink picker's own path; a drink sets THIRST 0.7 / 0.1 / 0.3 instead)
        if let f = d.string(forKey: "MealAuto") {
            await sleep(5)
            let free = StoreCatalog.item(f) == nil, sip = Consumables.with(id: f)?.kind == .drink
            let need: NeedKind = sip ? .thirst : .hunger
            let who: Int? = d.object(forKey: "MealJelly") != nil ? d.integer(forKey: "MealJelly") : nil          // (-MealJelly n: a single-Jelbie meal; the others roam)
            if !free { care.store.grant(f, 3) }
            for (i, h) in [Float(0.7), 0.1, 0.3].enumerated() where care.jellies.indices.contains(i) { care.needs(for: i).set(need, h) }
            if !free { care.feedSnack(f, jelly: who) } else if sip { care.drink(f, jelly: who) } else { care.feed(f, jelly: who) }
            // -MealRepeat s: serve the same meal again every s seconds (a capture aid for watching the tray over a long take)
            let again = d.double(forKey: "MealRepeat")
            while again > 0 {
                await sleep(again)
                if !free { care.store.grant(f, 3) }
                for (i, h) in [Float(0.7), 0.1, 0.3].enumerated() where care.jellies.indices.contains(i) { care.needs(for: i).set(need, h) }
                if !free { care.feedSnack(f, jelly: who) } else if sip { care.drink(f, jelly: who) } else { care.feed(f, jelly: who) }
            }
        }
        // capture aid: -LobbyTier sandcastle|shore|reef|tidal and -LobbyCourse puddle|ripple|splash|wave|tsunami|whirlpool pick that court / course (locked or not) to see its blurb
        if let t = d.string(forKey: "LobbyTier").flatMap(VolleyTier.init(rawValue:)) { care.volley.book.chosen = t }
        if let t = d.string(forKey: "LobbyCourse").flatMap(CourseTier.init(rawValue:)) { care.race.courseTier = t }
        // capture aid: -LobbySeed reset|wins|blocked|dress (any of them, e.g. "reset wins"): wins on Puddle and Ripple for the first Jelbie (Ripple picked), and a meal out so the lobbies show their blocker line
        if let m = d.string(forKey: "LobbySeed") {
            await sleep(2)
            let c = care.jellies.first?.character ?? 0
            if m.contains("reset") { care.show.progress.resetAll() }
            if m.contains("reset") {          // a fresh Circuit record (a capture build keeps its saves between launches)
                care.race.progress.records = [:]; care.race.courseTier = .puddle
                for k in Set(Array(0..<JellyRoster.knownCount) + care.jellies.map(\.character)) { care.race.trophies.setShelf(JelbieTrophies(), character: k) }
            }
            if m.contains("dress") {          // the user's phone: Pip in a pink beanie and heart sunglasses, Moss bare (his daisy), Lavender in the Diamond J (her wings)
                let outfits: [String: [WearLook]] = ["pip": [.beaniePink, .heartShades], "moss": [], "lavender": [.diamondJ]]
                for j in care.jellies {
                    for sl in WearSlot.allCases { care.store.takeOff(sl, from: j.id) }
                    for l in outfits[j.name.lowercased()] ?? [] { care.store.grant(StoreCatalog.item(wearing: l)?.id ?? ""); _ = care.store.wear(l, on: j.id) }
                }
            }
            
            if m.contains("showcup") || m.contains("showocean") {          // Show lobby: a gold cup at Puddle and a silver at Pond (Pond picked); "showocean" clears up to Lagoon and picks Ocean
                let ranks: [ShowRank] = m.contains("showocean") ? [.puddle, .pond, .lagoon] : [.puddle, .pond]
                let th = ShowSchedule.theme(dayKey: GameCare.showDay)
                for (i, r) in ranks.enumerated() { care.show.progress.record(rank: r, place: i == 1 && !m.contains("showocean") ? 2 : 1, theme: th, character: c, burst: false, perfectDance: false, hatTrick: false) }
                care.show.progress.chosen = m.contains("showocean") ? .ocean : .pond
            }
            if m.contains("wins") {
                for t in [CourseTier.puddle, .ripple] { care.race.progress.record(tier: t, place: 1); care.race.trophies.recordRace(character: c, tier: t, place: 1) }
                _ = care.chooseCourse(.ripple)
            }
            if m.contains("wins3") {          // the trophy badge: the first Jelmiko has 3 wins on Ripple (the picked course), the second 1
                for _ in 0..<2 { care.race.progress.record(tier: .ripple, place: 1); care.race.trophies.recordRace(character: c, tier: .ripple, place: 1) }
                if care.jellies.count > 1 { care.race.trophies.recordRace(character: care.jellies[1].character, tier: .ripple, place: 1) }
            }
            if m.contains("trophymix") {          // capture aid (trophy-look-r1): the Trophies sheet with mixed awards: 1st on every race tier (5 wins, Champion), a Sandcastle volleyball win (the owner's screenshots)
                for t in CourseTier.allCases { care.race.trophies.recordRace(character: c, tier: t, place: 1) }
                care.race.trophies.recordVolleyWin(character: c, tier: .sandcastle)
                if m.contains("trophyshow") { care.show.progress.record(rank: .puddle, place: 1, theme: ShowSchedule.theme(dayKey: GameCare.showDay), character: c, burst: false, perfectDance: false, hatTrick: false) }          // ("trophymix trophyshow": also a Puddle Show cup + rosette + sticker)
            }
            if m.contains("trophycase") {          // capture aid: wins on every course + a Show cup on the wall case; "trophycard" opens its card, "trophyfocus" looks at the Puddle cup, "trophyoff" hides the case
                let one = m.contains("trophyone")          // "trophyone": a shelf with the Puddle cup only (the owner's real save)
                for t in (one ? [CourseTier.puddle] : CourseTier.allCases) { care.race.trophies.recordRace(character: c, tier: t, place: 1) }
                if !one {
                care.show.progress.record(rank: .puddle, place: 1, theme: ShowSchedule.theme(dayKey: GameCare.showDay), character: c, burst: false, perfectDance: false, hatTrick: false)
                care.race.trophies.recordShowCup(character: c, rank: .puddle, place: 1)
                }
                if m.contains("trophyold") { var sh = care.race.trophies.shelf(character: c); sh.won = sh.won?.filter { !$0.key.contains("puddle") }; care.race.trophies.setShelf(sh, character: c) }          // "trophyold": the Puddle win has no date
                if m.contains("trophyfull") {          // "trophyfull": also the 10 / 25 win trophies and a volleyball cup on every court (every kind of trophy the case can show)
                    var sh = care.race.trophies.shelf(character: c)
                    for t in [Trophy.wins10, .wins25] where !sh.has(t) { sh.earned.append(t.id); sh.stamp("trophy.\(t.id)", Date()) }
                    care.race.trophies.setShelf(sh, character: c)
                    for t in VolleyTier.allCases { care.race.trophies.recordVolleyWin(character: t == .sandcastle || t == .shore ? (c == 1 ? 2 : 1) : c, tier: t) }          // (the first two courts were won by another Jelmiko, so a card by winner has more than one block)
                }
                if m.contains("trophypair") {          // capture aid: "trophypair": a Sandcastle volleyball win by the first Jelmiko with the second (a Park friend "Pebble" when there is only one); "trophylong" is a Shore win with a Park friend of a long name
                    let a = care.jellies[0], b = care.jellies.count > 1 ? care.jellies[1] : nil
                    care.race.trophies.recordVolleyWin(character: a.character, tier: m.contains("trophylong") ? .shore : .sandcastle, name: a.name, partner: m.contains("trophylong") ? (nil, "Marshmallow Crumblecake") : b.map { ($0.character, $0.name) } ?? (nil, "Pebble"))
                }
                if m.contains("trophyoff") { care.setTrophyCase(visible: false) }
                if m.contains("trophycard") { await sleep(1); care.openTrophyCard() }
                if m.contains("trophyfocus") { await sleep(8); care.focusTrophy("cup.puddle") }
                if let steps = d.string(forKey: "TrophyScript") {          // capture aid: -TrophyScript "contest 6, volley.reef 6, none": after 8 s, focus each id in turn (or "none" = unfocus) with the given seconds between
                    await sleep(8)
                    for st in steps.split(separator: ",") {
                        let f = st.split(separator: " ").map(String.init)
                        if let id = f.first { if id == "none" { care.unfocusTrophy() } else { care.focusTrophy(id) } }
                        await sleep(Double(f.dropFirst().first ?? "5") ?? 5)
                    }
                }
                if m.contains("trophyswitch") { await sleep(8); care.focusTrophy("cup.puddle"); await sleep(5); care.focusTrophy("cup.ripple") }          // "trophyswitch": looks at one, then taps another
            }
            if m.contains("blocked") { care.store.grant("berries"); care.feed("berries") }          // (foods are fed from the bag now: one berry in it)
        }
        // capture aid: -GroomAuto picker|visit (the Jelly Spa picker after 4 s; visit also picks the Royal Pamper for everybody and goes, with 300 Drops)
        if let m = d.string(forKey: "GroomAuto") {
            await sleep(4)
            care.bath.wallet.add(max(0, 300 - care.bath.wallet.count), silent: true)
            care.bath.grime.dirt = 0.5
            care.requestGroom()
            if m == "visit" { await sleep(1.5); care.startGroom(.royal) }
        }
        #if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
        if d.string(forKey: "GlitchTour") != nil { Task { @MainActor in await GlitchTour.run(care: care) } }          // glitch-hunt-r1: the scripted scene tour (Melon/GlitchTour.swift)
        #endif
        // capture aid: -BlobGameDemo gclean runs Clean with scripted fake scrubs (starting from some dirt)
        if d.string(forKey: "BlobGameDemo") == "gclean" {
            for _ in 0..<600 where LaunchGate.shared.visible || care.lastBrain == nil { await sleep(0.1) }          // (a slow load: wait for the room and his brain)
            await sleep(3)
            care.bath.grime.dirt = 0.5
            care.bath.demo = true
            if d.double(forKey: "BathSpeed") > 1 { care.bath.demoSpeed = Float(d.double(forKey: "BathSpeed")) }
            if let k = d.string(forKey: "SoapKit") { let ids = k.split(separator: ",").map(String.init); for id in ids where care.store.count(id) < 1 { care.store.grant(id) }; care.armedSupplies[0] = ids }
            care.bath.demoHold = d.integer(forKey: "BathHold") != 0          // -BathHold 1: stop at every complete stage (captures)
            care.clean()
        }
        if d.string(forKey: "BlobGameDemo") == "soapcard" {          // capture aid: the "Pick a soap" card (the soaps in -SoapOwned are owned)
            for _ in 0..<600 where LaunchGate.shared.visible || care.lastBrain == nil { await sleep(0.1) }
            await sleep(3)
            let owned = (d.string(forKey: "SoapOwned") ?? "mintsoap,honeysoap").split(separator: ",").map(String.init).filter { !$0.isEmpty }          // -SoapOwned mintsoap,honeysoap (none: -SoapOwned "")
            for id in owned where care.store.count(id) < 1 { care.store.grant(id) }
            care.requestClean()
        }
        #if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
        if d.object(forKey: "Monkey") != nil || d.string(forKey: "MonkeyScript") != nil {          // no-stuck-r1: the soak monkey (Dev/MonkeySoak.swift), alongside the rest of the script
            let ui = MonkeySoak.Bindings(open: open, roster: roster, picker: picker, book: book, goOut: goOut)
            Task { @MainActor in await MonkeySoak.run(care: care, ui: ui) }
        }
        #endif
        if d.string(forKey: "FreezeScript") != nil || d.integer(forKey: "FreezeProbe") != 0 { for _ in 0..<600 where LaunchGate.shared.visible || care.lastBrain == nil { await sleep(0.1) }; await DevFreezeScript.run(care: care, script: d.string(forKey: "FreezeScript"), probe: d.integer(forKey: "FreezeProbe") != 0, sleep: sleep) }          // capture aid (DevFreezeScript.swift)
        if d.double(forKey: "NightSkipAfter") > 0 {          // capture aid: -NightSkipAfter <seconds> taps "Sleep until morning" (the moon button's call) once it is offered; use with -ClockHour 23 -SleepNow 1
            await sleep(d.double(forKey: "NightSkipAfter"))
            for _ in 0..<300 where !care.nightSkipOffered { await sleep(0.1) }
            NSLog("[nightskip] tap, offered=%d", care.nightSkipOffered ? 1 : 0)
            care.startNightSkip()
            let tapAt = d.double(forKey: "NightSkipTapAt"), wall0 = Date()          // -NightSkipTapAt <seconds into the cut-scene>: a player's tap on the cover
            var tapped = false
            while care.nightSkip.active {
                if tapAt > 0, !tapped, Date().timeIntervalSince(wall0) >= tapAt { tapped = true; care.skipNightCutscene(); NSLog("[nightskip] tapped") }
                NSLog("[nightskip] t=%.2f wall=%.2f cover=%.3f", care.nightSkip.t, Date().timeIntervalSince(wall0), care.nightSkip.cover)
                await sleep(0.25)
            }
            NSLog("[nightskip] ended wall=%.2f hour=%.2f", Date().timeIntervalSince(wall0), DayClock.shared.hour)
        }
        if let a = d.string(forKey: "GameAction") {
            await sleep(d.double(forKey: "GameActionDelay") > 0 ? d.double(forKey: "GameActionDelay") : 4)
            switch a {
            case "feed": care.feed()
            case "water": care.water()
            case "feed:pizza": care.feed("pizza")
            case "drink:soda": if care.store.count("soda") == 0 { care.store.grant("soda") }; care.drink("soda")          // soda is bought now: a capture grants one first
            case "feed:berries": care.feed("berries")
            case _ where FoodCaptureArgs.feedID(a) != nil: care.feed(FoodCaptureArgs.feedID(a) ?? "")          // -GameAction feed:<food id> (capture aid; the bag needs one for a store food: -FoodSeed 1)
            case "drink:water": care.drink("water")
            case "call": care.call()
            case "callall": care.comeHereEveryone()
            case "hug": _ = care.performTrick(.hug, jelly: care.focus.isActive ? care.voiceSubject : care.targetJelly)          // capture aid: the best-friends Hug (needs -BestHugUnlocked 1)
            case "roamhug": care.roamHug()          // capture aid: GameCare+RoamHug.swift
            case _ where a.hasPrefix("callids:"): care.beginFocus(ids: a.dropFirst(8).split(separator: ",").compactMap { Int($0) })          // -GameAction callids:1,2
            case "clean": care.clean()
            case "spa": if care.bath.wallet.count < 40 { care.bath.wallet.add(40, silent: true) }; care.groom.openPicker(all: [0]); care.startGroom(.quick)          // -GameAction spa: Jelmiko 0 alone to the Jelly Spa, the others stay home (capture aid; use with -SleepNow 1 and a long -GameActionDelay)
            case "park": care.requestPark(); if care.park.picking { care.startPark() }          // -GameAction park: the Town's Park row, then "Go to the park" with everybody picked (capture aid; shows the refusal line when blocked)
            default: care.wave()
            }
            // capture aid: -GameReleaseAfter <s> presses "Let Bob go" that long after the action
            if d.double(forKey: "GameReleaseAfter") > 0 {
                for _ in 0..<600 where !care.focus.isFocused { await sleep(0.1) }
                await sleep(d.double(forKey: "GameReleaseAfter"))
                withAnimation(CareMenu.spring) { care.release() }
            }
        }
        // capture aid: -VoiceLearned 1 pre-learns his name and every trick; -VoiceSay "<words>" simulates one hold after
        // ~2 s; -VoiceBook 1 opens the trick book after 2 s
        if d.integer(forKey: "VoiceLearned") != 0 { care.voice.debugLearnAll() }
        if d.integer(forKey: "VoiceBook") != 0 { await sleep(2); book.wrappedValue = true }
        // capture aid: -SpreadStart 1 sends Jellies 0, 1, 2 to the back-left, back-right and front-right corners and waits -SpreadWait s (default 9) before the rest of the script
        if d.integer(forKey: "SpreadStart") != 0 {
            await sleep(2)
            if let rf = GameCamera.roamFloor {
                let c = rf.extremeCorners
                for (i, k) in [2, 3, 1].enumerated() where c.indices.contains(k) { care.selectBrain(i)?.requestNow(.goTo(c[k])) }
            }
            await sleep(d.double(forKey: "SpreadWait") > 0 ? d.double(forKey: "SpreadWait") : 9)
        }
        if d.double(forKey: "VoiceHoldOpen") > 0 { await sleep(d.double(forKey: "VoiceDelay") > 0 ? d.double(forKey: "VoiceDelay") : 2); await care.voice.debugHoldOpen(d.double(forKey: "VoiceHoldOpen")) }
        if let words = d.string(forKey: "VoiceSay") {
            await sleep(d.double(forKey: "VoiceDelay") > 0 ? d.double(forKey: "VoiceDelay") : 2)
            if d.integer(forKey: "VoiceTyped") != 0 { care.voice.typed(words) }          // -VoiceTyped 1: the typed path (no mic needed: the simulator has none), the same decision a heard phrase takes
            else { await care.voice.simulate(words) }
        }
        #if DEBUG || SELECT_PREVIEW
        // capture aid: -BlobSelectPreview 3 -BlobSelectScript 1 double-taps Pip, switches to Moss, switches mid-draw back to Pip, then confirms
        if d.integer(forKey: "BlobSelectScript") != 0 {
            let sel = care.select
            await sleep(3)
            sel.doubleTap(1); await sleep(2.2)
            sel.doubleTap(2); await sleep(2.2)
            sel.doubleTap(0); await sleep(0.22)
            sel.doubleTap(1); await sleep(2.0)
            withAnimation(CareMenu.spring) { sel.confirm() }
            await sleep(3)
            sel.doubleTap(2); await sleep(1.5)
            withAnimation(CareMenu.spring) { sel.cancel() }
        }
        #endif
        // capture aid (night-meal-r1): -FeedAfterHome <s>: once the Show / race welcome home has begun, wait <s>, then Feed, and Water 45 s later (the owner's sequence); logs `[nightmeal]` lines
        if d.integer(forKey: "FeedAfterHome") != 0 {
            for _ in 0..<2400 where care.raceBook.returner == nil { await sleep(0.5) }
            await sleep(Double(d.integer(forKey: "FeedAfterHome")))
            for (name, act) in [("feed", { care.store.grant("berries"); care.feed("berries") }), ("water", { care.water() })] as [(String, () -> Void)] {
                NSLog("[nightmeal] %@ tap: callRunning=%d trayOut=%d group=%d", name, care.callRunning ? 1 : 0, care.trayOut ? 1 : 0, care.groupActive ? 1 : 0)
                act()
                for i in 0..<40 { await sleep(1); if care.dining.isPresent { NSLog("[nightmeal] %@ tray out after %d s", name, i + 1); break }; if i == 39 { NSLog("[nightmeal] %@ NO TRAY after 40 s callRunning=%d group=%d", name, care.callRunning ? 1 : 0, care.groupActive ? 1 : 0) } }
                for _ in 0..<150 where care.trayOut { await sleep(1) }
                NSLog("[nightmeal] %@ over trayOut=%d", name, care.trayOut ? 1 : 0)
                await sleep(5)
            }
        }
        if d.integer(forKey: "GameScript") != 0 {
            await sleep(16)
            await choose { care.feed() }
            await idleWait()
            await sleep(5)
            await choose { care.water() }
            await idleWait()
            await sleep(5)
            await choose { care.call() }
            await idleWait()
        }
    }

    /// The music scene the screen in front really wants, read from the model (not from change events, which a rebuilt view can miss).
    private var currentMusicScene: MusicScene {
        if model.care.cafe.inScene { return CafeTuning.music }
        if model.care.park.inScene { return ParkTuning.music }
        if model.care.volley.inScene { return model.care.volley.winMusic ? .results : .volley }          // a won match: the results jingle plays, the court track is out (as after a race win)
        return GameScreen.townMusic(town)
    }
    /// What each Town screen plays: the Shop its own loop, the Studio / Show lobby the studio practice loop, the Profile (TownScreen.condition) its own profile_1 loop; every other Town screen (the "Where To?" menu, the Track lobby, Friends, the Volleyball lobby) plays nothing of its own, so the home music carries on underneath (2026-11-09: the owner found the separate menu song a jarring sudden change).
    static func townMusic(_ t: TownScreen?) -> MusicScene {
        switch t {
        case nil: return .none
        case .shop?: return .shop
        case .studio?: return .studio
        case .condition?: return .profile          // the Profile screen (2026-11-22) plays its own calmer loop; the Studio keeps studio_practice_1
        default: return .none
        }
    }
    /// Done once per process (the rebuilt room runs `onAppear` again).
    nonisolated(unsafe) private static var adoptNowDone = false
    /// Development argument `-AdoptNow <name or id>` (gated like `-SetRoster`: `DevArgs.enabled`): about 4 s after the room appears, opens the Adoption Center, then 1 s later brings that Jelbie home through the very call the
    /// Adoption Center makes (`StartFlow.bringHome`), so the room is rebuilt and the bought-Jelbie arrival runs. `-AdoptAwayMin <minutes>` first backdates the needs stamp, as if the player had
    /// spent that long on the adoption screen (the stamp is what the new room measures its time away from: 5 minutes at night is the "already asleep" path). `-SetRoster` stops re-applying once he is bought.
    /// The tutorial's two eyes on the game (Tutorial/): the Jelmiko's circle on screen, and a plain snapshot of what is open. Nothing here changes the game.
    static func installTutorial(_ care: GameCare) {
        TutorialTargets.shared.jelmiko = { [weak care] size in
            guard let care, let p = ThoughtBubbleView.project(care.headWorld - SIMD3(0, BlobShape.H * 0.5, 0), size: size, focus: care.focus.blend) else { return nil }
            let d = min(size.width, size.height) * (0.34 + 0.2 * CGFloat(care.focus.blend))          // (the close-up: his drawn body is far bigger than the room circle)
            let x = min(max(p.x - d / 2, 8), max(size.width - d - 8, 8)), y = min(max(p.y - d / 2, 8), max(size.height - d - 8, 8))          // (kept on screen: he may stand at an edge)
            return CGRect(x: x, y: y, width: d, height: d)
        }
        Tutorial.shared.coverUp = { LaunchGate.shared.visible || TutorialSignals.shared.welcomeCover }
        TipBook.shared.coverUp = { LaunchGate.shared.visible || TutorialSignals.shared.welcomeCover }          // a tip card hides under the same covers (it is in its own window, above the game)
        Tutorial.shared.onFinale = { [weak care] in care?.fireGrandChampionConfetti() }
        Tutorial.shared.worldProvider = { [weak care] in
            guard let care else { return TutorialWorld() }
            var w = TutorialWorld()
            w.townOpen = TutorialSignals.shared.townOpen
            w.focusActive = care.focus.isActive
            w.focusLeaving = care.focus.phase == .leaving
            w.hearts = !(care.touchPlay?.hearts.isEmpty ?? true)
            w.hungry = care.needs.wantedNeed == .hunger
            w.trayOut = care.trayOut
            let c = TipContext.live(care)
            w.busy = c.race || c.show || c.volley || c.raceWait || c.cutscene || c.nightSkip || c.arranging || care.tripActive          // (not the tutorial's own hold, the meal or the close-up: the walkthrough uses those)
            w.sheetOpen = !TipBook.shared.holds.isEmpty
            w.targets = TutorialTargets.shared.ids
            w.menuOpen = w.targets.contains { $0.hasPrefix("row-") || $0 == "feed" || $0 == "come" }          // the menu is open exactly when its rows are on screen
            return w
        }
        if DevArgs.enabled, UserDefaults.standard.integer(forKey: "TutorialAuto") == 1, !Tutorial.shared.active {          // capture / UI-test aid: begin the real tutorial in this room from clean flags, optionally on a step
            Tutorial.shared.resetFlags()
            Tutorial.shared.begin(name: care.jellies.first?.name ?? "Bob", replay: false, run: false)
            if let id = UserDefaults.standard.string(forKey: "TutorialStep") { Tutorial.shared.jump(toID: id) }
        }
    }

    static func devAdoptNow(_ care: GameCare) {
        guard DevArgs.enabled, !adoptNowDone, let text = UserDefaults.standard.string(forKey: "AdoptNow"), let c = JellyRoster.characterID(named: text) else { return }
        adoptNowDone = true
        let awayMin = UserDefaults.standard.double(forKey: "AdoptAwayMin")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            let rareDay = UserDefaults.standard.integer(forKey: "RareDay") == 1          // `-RareDay 1`: he comes home in his rare colour, even next to a classic one of his species (pictures)
            guard rareDay || !JellyRoster.savedIDs().contains(c), JellyRoster.savedIDs().count < JellyRoster.maxCount else { NSLog("[adoptnow] not adopted (already home or room full)"); return }
            if awayMin > 0 {
                care.leftActive(at: Date().addingTimeInterval(-awayMin * 60))
                for j in care.jellies { j.needs.save(); j.grime.save() }
            }
            JellyRoster.setRosterSuspended = true
            StartFlow.shared.openAdoption()          // like the real flow: the room is gone while the picker is up (the old room must not see the bought-Jelbie flag)
            try? await Task.sleep(for: .seconds(1))
            NSLog("[adoptnow] bringHome %d (%@) away=%.0f min", c, JellyRoster.baseNames[c], awayMin)
            StartFlow.shared.bringHome(species: c, name: JellyRoster.baseNames[c], variant: rareDay ? JellyVariantBook.offer(species: c, dayKey: JellyVariantBook.dayKey()) : nil)
            NSLog("[adoptnow] roster now %@ current %@", JellyRoster.savedIDs().description, JellyRoster.current.description)
        }
    }
    /// Capture aid: `-StoreOpen town|shop|item|bag|studio|condition|show` opens that screen at launch; `-StoreSeed 1` fills the bag and the wallet first.
    static func launchTown() -> TownScreen? {
        guard DevArgs.enabled else { return nil }
        // capture aid: `-LobbyAuto volley|volleyTrain|volleyHow|track|trackHow` opens the Volleyball / Track lobby (and the sheet) at launch (the lobbies read the same argument)
        switch UserDefaults.standard.string(forKey: "LobbyAuto") {
        case "volley", "volleyTrain", "volleyHow": return .volley
        case "track", "trackHow", "trackUpgrade": return .track
        case "show", "showHow": return .studio          // (the Jelly Show lobby is the Studio now)
        default: break
        }
        if UserDefaults.standard.object(forKey: "OpenProfile") != nil, UserDefaults.standard.integer(forKey: "OpenProfileAfter") == 0 { return .condition }          // capture aid: `-OpenProfile <index>` opens that Jelmiko's Profile
        switch UserDefaults.standard.string(forKey: "StoreOpen") {
        case "town": return .town
        case "shop", "item": return .shop
        case "track": return .track
        case "studio": return .studio
        case "condition": return .condition
        case "show": return .studio
        default: return nil
        }
    }
    @MainActor static func runStoreDemo(model: MelonModel) async {
        guard DevArgs.enabled else { return }          // capture aids only (they grant Drops, the wardrobe, decor): never in an App Store archive
        let d = UserDefaults.standard
        // capture aid: -GrantTrick <rawValue> buys that Shop trick for everyone (the Tricks row shows it unlocked, the rest locked)
        if let g = d.string(forKey: "GrantTrick"), let t = VoiceTrick(rawValue: g) { model.care.store.grantTrickToEveryone(t) }
        // capture aid: -GrantSoccerNet 1 owns the Soccer net (as if bought in the Shop; it is never placeable)
        if d.integer(forKey: "GrantSoccerNet") != 0, model.care.store.count(DecorKind.minigoal.storeID) < 1 { model.care.store.grant(DecorKind.minigoal.storeID) }
        // capture aid: -ShowSeedGoods 1 makes a cared-for Jelbie for the Jelly Show: fed to the day's theme, bathed, Sway half learned, the three trick pages
        // bought and every trick learned, the wardrobe owned and dressed to the theme
        if d.integer(forKey: "ShowSeedGoods") != 0 {
            let care = model.care
            let theme = ShowSchedule.theme(dayKey: GameCare.showDay)
            for t in VoiceTrick.allCases { care.store.grantTrickToEveryone(t) }
            for l in WearLook.allCases { care.store.grant(StoreCatalog.item(wearing: l)?.id ?? "") }
            for j in care.jellies {
                for t in VoiceTrick.allCases { j.training.debugLearn(t, word: t.suggestion, reliability: t == .spin ? 0.6 : 0.75) }
                for t in WearTag.allCases { j.stats.setCondition(t.condition, t == theme.main ? 0.71 : t == theme.friend ? 0.62 : 0.4) }
                j.stats.nudge([theme.main.condition: 0.08, theme.friend.condition: 0.04], food: "Sushi")
                j.stats.learn(.sway, add: 0.4)
                j.grime.sparkle = 0.6; j.grime.dirt = 0
            }
            let wear: [WearLook] = WearLook.allCases.filter { $0.tags.contains(theme.main) && !WearLook.retired.contains($0) }
            var dressed: Set<WearSlot> = []
            for l in wear where !dressed.contains(l.slot) && l.slot != .face { care.store.wear(l, on: 0); dressed.insert(l.slot) }
            if !dressed.contains(.neck), let bow = WearLook.allCases.first(where: { $0.slot == .neck && $0.tags.contains(theme.friend) && !WearLook.retired.contains($0) }) { care.store.wear(bow, on: 0) }
            care.bath.wallet.add(max(0, 106 - care.bath.wallet.count), silent: true)
        }
        // capture aid: -WearList "bowtieSky,tutuPink,beanieHoney" -WearWho 0 owns and dresses that Jelbie (only those pieces) in exactly these looks
        if let list = d.string(forKey: "WearList") {
            let care = model.care
            let who = d.integer(forKey: "WearWho")
            for l in WearLook.allCases { care.store.grant(StoreCatalog.item(wearing: l)?.id ?? "") }
            for n in list.split(separator: ",") { if let l = WearLook(rawValue: String(n)) { _ = care.store.wear(l, on: who) } }
            // capture aid: -WearAlso <slot> buys a second copy of each of those looks and dresses that Jelbie in them too (matching outfits)
            if d.object(forKey: "WearAlso") != nil {
                let also = d.integer(forKey: "WearAlso")
                for n in list.split(separator: ",") { if let l = WearLook(rawValue: String(n)) { care.store.grant(StoreCatalog.item(wearing: l)?.id ?? "", 2); _ = care.store.wear(l, on: also) } }
            }
        }
        // capture aids for the tray spot (dev arguments only): `-TrayAt x,z` makes the next meal's tray land on the open spot nearest that point (a fixed spot, so a before / after meal can be compared);
        // `-ToyAt x,z` lays a stack of blocks there (a toy that stays put) (the tray must then land elsewhere)
        if DevArgs.enabled, let t = d.string(forKey: "TrayAt")?.split(separator: ",").compactMap({ Float($0) }), t.count == 2 {
            let want = SIMD2<Float>(t[0], t[1])
            DiningSpot.pickOpen = { open in open.min { simd_distance($0, want) < simd_distance($1, want) } }
        }
        if DevArgs.enabled, let t = d.string(forKey: "ToyAt")?.split(separator: ",").compactMap({ Float($0) }), t.count == 2 {
            model.care.store.grant(DecorKind.blocks.storeID)
            if let p = model.care.store.place(DecorKind.blocks.storeID) { _ = model.care.store.move(p.uid, to: SIMD2(t[0], t[1])) }
        }
        // capture aid (dev arguments only): -TrickSeed 1 gives the first Jelmiko the Moonwalk, Sing and Take a bow tricks (for recording a voice command with his name)
        if DevArgs.enabled, d.integer(forKey: "TrickSeed") != 0 { for t in [VoiceTrick.moonwalk, .sing, .bow] { model.care.store.grantTrick(t, to: 0) } }
        // capture aid: -FoodSeed 1 puts three of each power-up food in the bag (no perks, no coins): for recording meals
        if FoodCaptureArgs.foodSeed(defaults: d) {
            for id in ["sushi", "popsicle", "taco", "donut", "nuggets", "onigiri", "cookie", "fries"] where model.care.store.count(id) < 3 { model.care.store.grant(id, 3 - model.care.store.count(id)) }
        }
        // capture aid: -CareSeed 1 owns two bars of every soap (and 200 Drops); -SoapKit mintsoap (with -BlobGameDemo gclean) picks that soap for the bath; -BlobGameDemo soapcard opens the pick card
        if d.integer(forKey: "CareSeed") != 0 {
            for id in Soap.boughtIDs where model.care.store.count(id) < 2 { model.care.store.grant(id, 2 - model.care.store.count(id)) }
            model.care.bath.wallet.add(max(0, 200 - model.care.bath.wallet.count), silent: true)
        }
        // capture aid: -CondSeed 1 gives every Jelmiko mid-level jars (Cute 52, Sweet 38, Sparkly 65, Cool 38, Sporty 66), an earlier Donut meal then a Sushi meal
        // (the Sushi jars show the "+1" droplet), half Glow, and owns two Sushi and one Smoothie only (so the Cute / Sparkly cards list an owned food, Sweet / Sporty an owned drink, Cool only Shop items); -CondJar <style> opens that jar's card
        if d.integer(forKey: "CondSeed") != 0 {
            for _ in 0..<300 where LaunchGate.shared.visible { try? await Task.sleep(nanoseconds: 100_000_000) }
            let care = model.care
            care.store.grantStarterIfNeeded()
            if care.store.count("sushi") < 2 { care.store.grant("sushi", 2 - care.store.count("sushi")) }
            if care.store.count("smoothie") < 1 { care.store.grant("smoothie") }
            for j in care.jellies {
                for (k, v) in [(ConditionKey.cute, Float(0.42)), (.sweet, 0.30), (.sparkle, 0.55), (.cool, 0.38), (.sporty, 0.66)] { j.stats.setCondition(k, v) }
                j.stats.nudge([.sweet: 0.08, .cute: 0.0], food: "Donut")
                j.stats.nudge([.cute: 0.10, .sparkle: 0.10], food: "Sushi")
                j.grime.sparkle = 0.5; j.grime.dirt = 0
            }
        }
        if DevArgs.enabled, d.integer(forKey: "ToySeed") != 0 { for k in BallToy.kinds { model.care.store.grant(k.storeID) }; model.care.store.grant("toy-bubbleWand") }          // capture aid: -ToySeed 1 owns the toys, so the Play row has toys to show and scroll
        guard d.integer(forKey: "StoreSeed") != 0 else { return }
        let care = model.care
        care.store.grantStarterIfNeeded()
        for (id, n) in [("sushi", 2), ("donut", 1), ("nuggets", 3), ("lavender", 1), ("fries", 1)] where care.store.count(id) < n { care.store.grant(id, n - care.store.count(id)) }
        if d.integer(forKey: "StoreSeed") >= 2 {          // -StoreSeed 2 (capture aid): bought drinks too, so the Drink row has something to scroll
            for (id, n) in [("boba", 2), ("smoothie", 1), ("lemonade", 3), ("cocoa", 1)] where care.store.count(id) < n { care.store.grant(id, n - care.store.count(id)) }
        }
        care.store.grant("shoe-mint"); care.store.grant("shoe-rain")
        if care.bath.wallet.count < 60 { care.bath.wallet.add(60 - care.bath.wallet.count, silent: true) }
        care.jelly(0)?.perks.grant(.cozy); care.jelly(0)?.perks.grant(.zoomies, duration: 25 * 60)
        care.jelly(1)?.perks.grant(.fullBelly, duration: 3 * 3600 + 20 * 60)
        if d.string(forKey: "StoreWear") != nil { care.store.wear(.sneakerMint, on: 0) }
        // capture aid: -WearSeed 1 owns the whole wardrobe (and the medal); -WearSeed 2 also dresses Bob, Pip and Moss in three outfits
        if d.integer(forKey: "WearSeed") != 0 {
            for l in WearLook.allCases { care.store.grant(StoreCatalog.item(wearing: l)?.id ?? "") }
            care.store.awardMedal()
            care.bath.wallet.add(max(0, 400 - care.bath.wallet.count), silent: true)
            if d.integer(forKey: "WearSeed") == 2 {
                let o: [[WearLook]] = [[.capTeamPink, .bibPink, .sneakerCoral], [.flowerCrown, .bowtieSky, .glitterShoes], [.crownGold, .diamondJ, .capeHero, .balletPink]]
                for (i, ls) in o.enumerated() { for l in ls { care.store.wear(l, on: i) } }
            }
        }
        // wardrobe-redesign-r1 capture aids (dev arguments only): -LooksSeed 1 saves three looks for Jelmiko 0 (needs -WearSeed 2); -WearAging 1 makes most owned pieces old (bought 40 days ago, three worn lately)
        if DevArgs.enabled, d.integer(forKey: "WearAging") != 0 {
            let all = WearGenerated.rows.map(\.look).filter { WearLook.pieces.contains($0) || $0.isShoe }
            var bought: [String: Double] = [:], worn: [String: Double] = [:]
            let now = Date().timeIntervalSince1970
            for (i, l) in all.enumerated() { bought[l.rawValue] = now - (i < 4 ? 86_400 : 40 * 86_400); if i % 9 == 5 { worn[l.rawValue] = now - 3 * 86_400 } }
            care.store.saved.boughtAt = bought; care.store.saved.wornLookAt = worn; care.store.save()
        }
        if DevArgs.enabled, d.integer(forKey: "LooksSeed") != 0 {
            care.store.saveLook(of: 0)
            let o: [[WearLook]] = [[.crownGold, .capeHero, .balletPink], [.flowerCrown, .bowtieSky, .glitterShoes]]
            for ls in o { for s in WearSlot.allCases { care.store.takeOff(s, from: 0) }; for l in ls { _ = care.store.wear(l, on: 0) }; care.store.saveLook(of: 0) }
            care.store.renameLook(2, to: "Gala")
        }
        // capture aid: -TryOnSweep <path> runs the try-on / preview sweep in the real app (Store/TryOnSweep.swift)
        if DevArgs.enabled, let sweepPath = d.string(forKey: "TryOnSweep") {
            for _ in 0..<300 where LaunchGate.shared.visible { try? await Task.sleep(nanoseconds: 100_000_000) }
            await TryOnSweep.run(care: model.care, path: sweepPath)
        }
        // capture aid: -StoreDecor 1 owns one of every decor piece (a second plant) and puts the first few in the room; -StoreDecor 2 fills the room (10 spots)
        if d.integer(forKey: "StoreDecor") != 0 {
            for k in DecorKind.allCases where !k.isRetired { care.store.grant(k.storeID) }
            care.store.grant(DecorKind.plant.storeID)
            care.bath.wallet.add(max(0, 120 - care.bath.wallet.count), silent: true)
            if care.store.placedDecor.isEmpty {
                let order: [DecorKind] = d.integer(forKey: "StoreDecor") == 2 ? DecorTuning.fullRoom : [.aquarium, .plant, .ball]
                for k in order { _ = care.store.place(k.storeID) }
            }
            if d.integer(forKey: "DoubleTapDemo") != 0 {          // capture aid: a double tap on the first piece (the demo drag follows in Store/DecorUI.swift)
                try? await Task.sleep(nanoseconds: UInt64((d.double(forKey: "DoubleTapDelay") > 0 ? d.double(forKey: "DoubleTapDelay") : 20) * 1e9))
                if let uid = care.store.placedDecor.first?.uid { care.pickUpDecor(uid) }
            }
            if d.integer(forKey: "ArrangeDemo") != 0 { try? await Task.sleep(nanoseconds: 1_000_000_000); care.beginArrange(care.store.placedDecor.first?.uid) }          // arrange mode with the demo drag (Store/DecorUI.swift)
        }
    }

    static func makeGameModel(jellyCount: Int = JellyRoster.launchCount(), preview: Bool = false) -> MelonModel {
        LaunchTiming.mark("room build begins")
        let m = LaunchTiming.span("MelonModel") { MelonModel(jellyCount: jellyCount, preview: preview) }
        m.gameMode = true
        m.palette = .blue   // user 2026-10-16: pink is too close to Kirby; model default stays .blush (BaseBody lock)
        return m
    }
}

/// Small matte cream circle with an SF Symbol.
struct GameCircleButton: View {
    let systemName: String
    let label: String
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size > 44 ? 23 : 20, weight: .semibold))
                .foregroundStyle(Color(red: 0.42, green: 0.34, blue: 0.30))
                .frame(width: size, height: size)          // 44 pt minimum hit target
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hudFrost(in: .circle)          // Liquid Glass (iOS 26)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: systemName) }
    }
}

// MARK: - Care menu

/// The one main HUD control (side of the screen): the paw expands upward into the GROUP controls (nobody highlighted) or into the highlighted
/// Jelbie's INDIVIDUAL controls (HUDControls.swift decides the rows and what they do).
struct CareMenu: View {
    @Binding var open: Bool
    let care: GameCare
    /// A thought bubble tap asks for a picker to be unfolded (Feed or Drink).
    @Binding var openPicker: ConsumableKind?
    /// Dress / Play / Decor ask the screen for the Bag on a tab; Compete asks for the Track / Show screens.
    var openBag: (BagSheet.BagTab, Int) -> Void = { _, _ in }
    var openTown: (TownScreen, Int) -> Void = { _, _ in }
    /// The name header's Profile button (profile-entry-r1).
    var openProfile: (Int) -> Void = { _ in }
    /// The measured width of the HUD (the game screen's geometry; 0 = not measured yet) and the iPad scale (1 on iPhone), passed down so a Split View / Stage Manager resize or a rotation reaches the picker.
    var windowWidth: CGFloat = 0
    var padScale: CGFloat = 1

    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.72)
    /// Closing is a quick calm fade in place: easeOut so it starts on the first frame, no overshoot (the spring above bounces, which threw the leaving rows sideways).
    static let fadeOut = Animation.easeOut(duration: 0.17)
    static let cream = Color(red: 0.97, green: 0.94, blue: 0.88)
    static let brown = Color(red: 0.42, green: 0.34, blue: 0.30)

    /// "waterbottle.fill" exists on the deployment target (iOS 26); keep the drop as a fallback.
    static let waterSymbol = UIImage(systemName: "waterbottle.fill") != nil ? "waterbottle.fill" : "drop.fill"
    static let cleanSymbol = UIImage(systemName: "bubbles.and.sparkles") != nil ? "bubbles.and.sparkles" : "sparkles"
    static let raceSymbol = UIImage(systemName: "flag.checkered") != nil ? "flag.checkered" : "flag.fill"

    private var mode: HUDMode { frozenMode ?? HUDMenu.mode(care) }
    /// The mode a tapped row ran in, held while the menu closes: Come here / Clean clear the highlight, and the rows must not flip to the group labels mid-fade.
    @State private var frozenMode: HUDMode?
    /// The menu was opened by a highlight: its rows arrive together on a short ease (the paw's own unfold keeps the spring and the stagger).
    @State private var quickOpen = false
    private func openForHighlight() {
        quickOpen = true; frozenMode = nil; picker = nil; competeRow = false; trickRow = false
        if !open { withAnimation(.easeOut(duration: 0.12)) { open = true } }
    }

    /// The rows' natural size (they scroll when the screen is too short).
    @State private var careNatural: CGSize?
    /// Which picker is unfolded under its row: Feed (every food in the bag, one scrolling row) and Drink (water, bought drinks (soda too), one scrolling row).
    @State private var picker: ConsumableKind?
    /// The width the unfolded picker row wants (it scrolls sideways when the screen is narrower).
    @State private var pickerWidth: CGFloat = 0
    /// Compete is unfolded into its two chips (Track / Jelly Show).
    @State private var competeRow = false
    /// Tricks is unfolded into one scrolling row of chips (what this Jelbie knows, then the locked ones with their price).
    @State private var trickRow = false
    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.dynamicTypeSize) private var dts
    @Environment(\.accessibilityReduceMotion) private var reduceMotionEnv
    @AccessibilityFocusState private var focusedRow: HUDItem?
    private var calm: Bool { reduceMotionEnv || A11ySettings.shared.reduceMotion }
    private var tight: Bool { vsc == .compact }          // (an iPad window is never that short, so iPad landscape keeps the roomy rows)          // a phone on its side: only ~400 pt of height, so the rows shrink
    private var ms: CGFloat { HUDLayout.menuScale(padScale: padScale, tight: tight) }          // the one size token of this menu (HUDLayout.menuScale)
    private var iconSize: CGFloat { tight ? 44 : (54 * ms).rounded() }          // iPad: bigger targets on a big screen (54 x the iPad scale, ~64-70)
    private var rowGap: CGFloat { tight ? 5 : (14 * ms).rounded() }

    var body: some View {
        // A phone on its side has no room for the picker row AND every other row: while Feed / Drink is unfolded only those two rows stay (Play, Bedtime come back when it folds).
        let all = HUDMenu.visibleItems(mode, care: care)
        let items = all          // (the Feed / Drink / Play options and the Tricks / Compete chips no longer live inside the column, so no row is ever sent away to make room for them)
        CareScroller(natural: $careNatural, reserved: tight ? 58 : 72 * ms) {
            VStack(alignment: .trailing, spacing: rowGap) {
                if open {
                    ForEach(Array(items.enumerated()), id: \.element.rawValue) { index, item in
                        row(item, count: items.count, index: index)
                    }
                }
            }
            .padding(.bottom, open ? rowGap : 0)          // the gap between the rows and the paw (the paw is outside the scroll)
            .transaction { $0.animation = nil }          // (the column's own layout is never animated: on the paw's spring the gap and the rows moved a few points while the menu opened; each row fades by its own transition)
        } footer: {
            mainButton
        }
        .transaction(value: open) { $0.animation = nil }          // opening / closing never springs the column's layout (it bobbed ~10 pt for 3 frames); the rows fade by their own transitions and the paw animates itself
        // The Feed / Drink / Play options sit OUTSIDE the column, in one fixed place: above the rows (a phone held upright) or beside them (a phone on its side). The five rows never move for them.
        .overlay(alignment: pickerAlignment) { pickerOverlay }
        .onChange(of: open) { _, isOpen in
            if !isOpen { picker = nil; competeRow = false; trickRow = false; quickOpen = false }
            else if UIAccessibility.isVoiceOverRunning { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focusedRow = HUDMenu.visibleItems(mode, care: care).first } }      // focus moves into the opened rows
        }
        .onChange(of: care.highlightedJelly) { _, now in if now == nil { withAnimation(Self.spring) { picker = nil; competeRow = false; trickRow = false } } else if care.select.menuWanted(for: now) { openForHighlight() } }          // a creature was just picked (the outline starts drawing, the menu does not wait for the glow) or the pick moved: the menu is up at once on that creature's rows; cleared: nothing opens
        .onChange(of: care.select.highlightActs) { _, _ in if care.select.menuWanted(for: care.highlightedJelly) { openForHighlight() } }          // the same creature highlighted again (nothing else changed): the menu opens again
        .onAppear { if care.highlightedJelly != nil, care.select.menuWanted(for: care.highlightedJelly), !care.focus.isActive, !care.bath.active, !care.tripActive, !care.arranging { openForHighlight() } }          // a highlight already present when the screen appears (back from a store / Show / park screen): the menu is open on it
        .onChange(of: picker) { _, k in care.pickerShowing = k != nil }          // the need bubbles stay out of the way of an open Feed / Drink / Play row
        .task {          // capture aid (dev arguments only): `-TipShow tricks` taps the first Jelmiko and opens his trick chips
            guard DevArgs.enabled, TipBook.launchOverrides().show == "tricks" else { return }
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            care.tapJelly(0)
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation(Self.spring) { open = true; trickRow = true }
        }
        .onChange(of: openPicker) { _, k in
            guard let k else { return }
            openPicker = nil
            if case .individual = mode {          // Feed / Drink live in the group menu: drop the highlight, then unfold the picker there (after the highlight's own reset)
                care.clearHighlight()
                DispatchQueue.main.async { withAnimation(Self.spring) { open = true; picker = k } }
                return
            }
            withAnimation(Self.spring) { open = true; picker = k }
        }
    }

    private var pickerAlignment: Alignment { tight ? .topLeading : .topTrailing }
    /// The Feed / Drink / Play options and the Tricks / Compete chips, drawn over the room next to the column (never inside it).
    @ViewBuilder private var pickerOverlay: some View {
        if open, picker != nil || trickRow || competeRow {
            let size = pickerSize
            stripContent
                .fixedSize(horizontal: false, vertical: true)          // (the sideways scroll would otherwise take the column's whole height)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { pickerSize = $0 }
                .offset(x: tight ? -(size.width + 12) : 0, y: tight ? 0 : -(size.height + (8 * ms).rounded()))          // upright: just above the top row; on its side: just left of the column
                .opacity(size == .zero ? 0 : 1)          // (not drawn until measured, so it never shows in the wrong place)
                .transition(.opacity.animation(.easeOut(duration: 0.14)))
        }
    }
    @ViewBuilder private var stripContent: some View {
        if let k = picker { pickerRow(kind: k).background { pickerTip(k) } }
        else if trickRow { trickChips.background { TipAnchor("tricks") } }
        else if competeRow { competeChips }
    }
    @State private var pickerSize: CGSize = .zero
    /// The width the unfolded Tricks / Compete chips want (they scroll sideways inside their own strip when the screen is narrower).
    @State private var chipsWidth: CGFloat = 0
    /// What the strip may take: the HUD row less the left rail and gaps, and on its side less the column the strip sits beside.
    private var stripCap: CGFloat { max(160, (windowWidth > 0 ? windowWidth : 390) - 150 * padScale - (tight ? (careNatural?.width ?? 170) + 36 : 0)) }
    /// A strip of chips: scrolls sideways inside its own bounds, a soft fade (22 pt) on a side that has more beyond it, and a clear gap before the column's label.
    private func chipStrip<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content()
                .padding(.horizontal, 8).padding(.vertical, 6 * ms)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { chipsWidth = $0 }
        }
        .frame(width: min(max(chipsWidth, 1), stripCap))
        .onScrollGeometryChange(for: StripEdges.self) { g in
            StripEdges(lead: g.contentOffset.x + g.contentInsets.leading > 1, trail: g.contentOffset.x + g.containerSize.width < g.contentSize.width - 1)
        } action: { _, e in stripEdges = e }
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [stripEdges.lead ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: 22)
                Rectangle().fill(Color.black)
                LinearGradient(colors: [.black, stripEdges.trail ? .clear : .black], startPoint: .leading, endPoint: .trailing).frame(width: 22)
            }
        }
        .padding(.trailing, 8)
    }
    private struct StripEdges: Equatable { var lead = false, trail = false }
    @State private var stripEdges = StripEdges()
    @ViewBuilder private func pickerTip(_ k: ConsumableKind) -> some View {
        if k == .food { TipAnchor("feed") } else if k == .toy { TipAnchor("play") }
    }

    /// A chip of an unfolded row: springs out in order, fades out in place quickly with no bounce. Reduce Motion: fade only.
    private func chipTransition(_ i: Int) -> AnyTransition {
        if calm { return .opacity }
        return .asymmetric(insertion: .scale(scale: 0.3, anchor: .trailing).combined(with: .opacity).animation(Self.spring.delay(Double(i) * 0.05)),
                           removal: .scale(scale: 0.9, anchor: .trailing).combined(with: .opacity).animation(Self.fadeOut))
    }

    /// The Feed row lists only foods the player owns (a food at 0 is not shown at all).
    static func foodIsListed(count: Int) -> Bool { count > 0 }
    /// The ids the Feed row lists for a bag (shop order), and the line shown when that is empty.
    static func feedRowIDs(bag: [String: Int]) -> [String] {
        StoreCatalog.items.compactMap { it in
            guard it.food != nil, it.kind != .drink, foodIsListed(count: bag[it.id] ?? 0) else { return nil }
            return it.id
        }
    }
    static let noFoodLine = "No food. Visit the Shop."

    /// One entry of the Feed / Drink row.
    private struct PickEntry: Identifiable {
        let id: String
        let name: String
        let art: AnyView
        let count: Int?          // nil = unlimited (water)
        let ident: String
        let run: () -> Void
        var out: Bool { count == 0 }
    }
    /// Feed: every food in the bag in shop order (foods, then treats), owned foods only. Drink: water, then the bought drinks (soda too).
    private func pickEntries(_ kind: ConsumableKind) -> [PickEntry] {
        let jelly = care.singledOutForFood
        let artSize: CGFloat = HUDLayout.isPad ? 72 : 50          // iPad: bigger picture cards
        if kind == .toy {
            return PlayToyRegistry.offered(book: care.store).compactMap { t in
                guard let item = StoreCatalog.item(t.storeID) else { return nil }
                return PickEntry(id: t.toyID, name: t.title, art: AnyView(ItemArt(item: item, size: artSize)), count: nil, ident: "play-toy-\(t.toyID)") { t.activate(care: care) }
            }
        }
        if kind == .drink {
            return care.drinkChoices.map { c in
                let item = c.stored ? StoreCatalog.item(forFood: c.id) : nil
                let art: AnyView = item.map { AnyView(ItemArt(item: $0, size: artSize)) } ?? AnyView(ConsumableArt(consumable: c, size: artSize))
                return PickEntry(id: c.id, name: c.name, art: art, count: item.map { care.store.count($0.id) }, ident: "care-drink-\(c.id)") { care.drink(c.id, jelly: jelly) }
            }
        }
        return StoreCatalog.items.compactMap { it in
            guard it.food != nil, it.kind != .drink else { return nil }
            let n = care.store.count(it.id)
            guard Self.foodIsListed(count: n) else { return nil }
            return PickEntry(id: it.id, name: it.name, art: AnyView(ItemArt(item: it, size: artSize)), count: n, ident: "care-food-\(it.id)") { care.feedSnack(it.id, jelly: jelly) }
        }
    }

    /// The Feed / Drink picker: ONE row of picture cards that scrolls sideways when it is wider than the screen.
    private func pickerRow(kind: ConsumableKind) -> some View {
        let entries = pickEntries(kind)
        let cap = max(160, (windowWidth > 0 ? windowWidth : 390) - 150 * padScale - (tight ? (careNatural?.width ?? 170) + 36 : 0))          // what the HUD row leaves beside the left rail (margins 16 x 2, rail 62, gaps, the menu's own padding); on its side the options sit left of the column, so its width comes off too
        let noFood = kind == .food && entries.isEmpty          // an empty bag: say where food comes from
        let pad = HUDLayout.isPad
        let toyRow = kind == .toy          // (toy-fix-r1 G1: the Play strip too has cards of one fixed width on a phone, so the menu column is made as wide as the strip up front: the measured width lagged and the column clipped the strip's first cards)
        let chipW: CGFloat = pad ? 108 : 84          // iPad: chips of one fixed width, so the row's width is known up front (the measured width lagged and clipped the first chip)
        let fixedRow = pad || toyRow
        let padRowW = CGFloat(entries.count) * chipW + CGFloat(max(0, entries.count - 1)) * 10 + 16
        let noToys = kind == .toy && entries.isEmpty          // no toy bought yet: the button goes to the Shop's Toys tab
        return VStack(spacing: 2) {
        if !noFood { ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                    Button {
                        guard !e.out else { return }
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
                        e.run()
                        withAnimation(Self.spring) { picker = nil; open = false }
                    } label: {
                        VStack(spacing: 3) {
                            e.art.overlay(alignment: .topTrailing) {
                                if let n = e.count {
                                    Text("\(n)").jFont(11, .black).foregroundStyle(.white)
                                        .frame(minWidth: 18, minHeight: 18).background(Circle().fill(FocusStyle.pink)).offset(x: 5, y: -5)
                                }
                            }
                            .opacity(e.out ? 0.45 : 1)
                            Text(e.name).jFont(pad ? 14 : 11, .semibold).foregroundStyle(Self.brown).lineLimit(1).minimumScaleFactor(fixedRow ? 0.7 : 1)
                                .frame(maxWidth: fixedRow ? chipW - 12 : nil)
                                .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Self.cream))
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(width: toyRow && !pad ? chipW : nil)
                    .tutorialTarget(kind == .food && i == 0 ? "food" : nil, shape: .rounded(16))
                    .accessibilityIdentifier(e.ident)
                    .accessibilityLabel(e.count.map { $0 == 0 ? "\(e.name), none left" : "\(e.name), \($0) left" } ?? e.name)
                    .transition(chipTransition(i))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pickerWidth = $0 }
        }
        .frame(width: min(fixedRow ? padRowW : max(pickerWidth, 1), cap))
        .onScrollGeometryChange(for: StripEdges.self) { g in          // more to scroll to on which side (drawing only)
            StripEdges(lead: g.contentOffset.x + g.contentInsets.leading > 1, trail: g.contentOffset.x + g.containerSize.width < g.contentSize.width - 1)
        } action: { _, e in stripEdges = e }
        .mask {          // a soft fade (22 pt) on a side that has more content beyond it, so a card or label is never cut hard (and none when there is nothing more that way)
            HStack(spacing: 0) {
                LinearGradient(colors: [stripEdges.lead ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: 22)
                Rectangle().fill(Color.black)
                LinearGradient(colors: [.black, stripEdges.trail ? .clear : .black], startPoint: .leading, endPoint: .trailing).frame(width: 22)
            }
        }
        .padding(.trailing, 8)          // the strip stops short of the Feed label / button column with a clear gap
        }
            if noToys {
                Button {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
                    ShopTab.pending = .toys
                    withAnimation(Self.spring) { picker = nil; open = false }
                    openTown(.shop, care.targetJelly)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bag.fill").font(.system(size: 13, weight: .bold))
                        Text("No toys yet. Find some in the Shop").jFont(12, .bold).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Self.brown)
                    .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 44)
                    .background(Capsule().fill(Self.cream).shadow(color: Color(red: 0.3, green: 0.2, blue: 0.12).opacity(0.18), radius: 6, y: 2))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: cap)
                .accessibilityIdentifier("play-toys-empty")
                .accessibilityLabel("No toys yet. Open the Shop's toys")
            }
            if noFood {
                Text(Self.noFoodLine).jFont(12, .bold).foregroundStyle(Self.brown)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(RoundedRectangle(cornerRadius: 16).fill(Self.cream))
                    .frame(maxWidth: cap)
                    .accessibilityIdentifier("care-feed-empty-hint")
                    .tutorialTarget("feed-empty", shape: .rounded(16))
            }
        }
        .toyMenuAutoClose(enabled: kind == .toy) { if picker == .toy { withAnimation(Self.spring) { picker = nil } } }          // (the toy menu: closes itself after 1.5 s with no touch on it)
    }

    /// Tricks unfolds into ONE row of chips that scrolls sideways: the tricks this Jelbie knows (tap = he does it now), then the locked ones
    /// (dimmed, with the price; tap opens the Shop's Tricks tab). A single reason line shows when he cannot perform right now.
    private var trickChips: some View {
        let id: Int = { if case .individual(let n) = mode { return n }; return care.targetJelly }()
        let chips = care.trickMenu(jelly: id)
        let blocker = care.trickBlocker(jelly: id)
        return VStack(alignment: .trailing, spacing: 4) {
            if let blocker {
                Text(blocker).jFont(12 * ms, .bold).foregroundStyle(Self.brown)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(RoundedRectangle(cornerRadius: 16).fill(Self.cream))
                    .padding(.trailing, 8)
                    .accessibilityIdentifier("hud-tricks-blocker")
            }
            chipStrip {
                HStack(spacing: 10 * ms) {
                    ForEach(Array(chips.enumerated()), id: \.element.id) { i, c in
                        trickChip(c, jelly: id, blocked: blocker != nil, index: i)
                    }
                }
            }
        }
        .frame(maxWidth: stripCap, alignment: .trailing)
    }

    private func trickChip(_ c: GameCare.TrickChip, jelly id: Int, blocked: Bool, index i: Int) -> some View {
        let t = c.trick
        let stars = ShowTrickInfo.difficulty(t)
        let dim = c.known ? blocked : true
        let label = c.known ? (blocked ? "\(t.title), not now" : t.title) : (c.hint.map { "\(t.title), locked. \($0)" } ?? "\(t.title), locked, \(c.price) coins, opens the Shop")
        return Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
            if c.known {
                guard !blocked else { return }
                if care.performTrick(t, jelly: id) { withAnimation(Self.spring) { trickRow = false; open = false } }
            } else if let hint = c.hint {
                GameMessageCenter.shared.post(hint, icon: "heart.fill", identifier: "best-hug-locked")          // (a lock that is not a price: nothing to buy, the line says how)
            } else {
                ShopTab.pending = .tricks
                withAnimation(Self.spring) { trickRow = false; open = false }
                openTown(.shop, id)
            }
        } label: {
            VStack(spacing: 3) {
                HStack(spacing: 6 * ms) {
                    Image(systemName: VoiceTrickBook.symbol(t)).font(.system(size: 15 * ms, weight: .semibold))
                    Text(t.title).jFont(15 * ms, .semibold).lineLimit(1)
                }
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { k in Image(systemName: k < stars ? "star.fill" : "star").font(.system(size: 9 * ms, weight: .black)).foregroundStyle(k < stars ? ShowUI.goldDeep : Self.brown.opacity(0.35)) }
                    if !c.known, c.hint != nil {
                        Image(systemName: "heart.fill").font(.system(size: 10 * ms, weight: .bold)).foregroundStyle(Color(red: 0.914, green: 0.541, blue: 0.643)).padding(.leading, 4)
                    } else if !c.known {
                        Image(systemName: "lock.fill").font(.system(size: 10 * ms, weight: .bold)).padding(.leading, 4)
                        JellyCoinIcon(size: 12 * ms)
                        Text("\(c.price)").jFont(11 * ms, .black)
                    }
                }
            }
            .foregroundStyle(Self.brown)
            .padding(.horizontal, 14 * ms).padding(.vertical, 4 * ms).frame(minHeight: 44 * ms)
            .background(Capsule().fill(Self.cream).shadow(color: Color(red: 0.3, green: 0.2, blue: 0.12).opacity(0.2), radius: 6, y: 2))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
            .opacity(dim ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("hud-trick-\(t.rawValue)").accessibilityLabel(label)
        .transition(chipTransition(i))
    }

    /// Compete unfolds into Track (train or race) and Jelly Show, for the highlighted Jelbie.
    private var competeChips: some View {
        let id: Int = { if case .individual(let n) = mode { return n }; return care.targetJelly }()
        let opts: [(String, String, TownScreen, Bool, String)] = [("Jelly Race", Self.raceSymbol, .track, care.canRace(jelly: id), "hud-compete-track"),
                                                                    ("Jelly Show", "sparkles", .studio, care.canShow(jelly: id), "hud-compete-show"),
                                                                    ("Jelly Volleyball", UIImage(systemName: "figure.volleyball") != nil ? "figure.volleyball" : "sportscourt.fill", .volley, care.canVolley(jelly: id), "hud-compete-volley")]
        return chipStrip { HStack(spacing: 10 * ms) {
            ForEach(Array(opts.enumerated()), id: \.offset) { i, o in
                Button {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
                    if case .town(let t, let who) = HUDMenu.compete(o.2, id: id) { openTown(t, who) }
                    withAnimation(Self.spring) { competeRow = false; open = false }
                } label: {
                    HStack(spacing: 6 * ms) {
                        Image(systemName: o.1).font(.system(size: 15 * ms, weight: .semibold))
                        Text(o.0).jFont(15 * ms, .semibold)
                    }
                    .foregroundStyle(Self.brown)
                    .padding(.horizontal, 14 * ms).frame(minHeight: 44 * ms)
                    .background(Capsule().fill(Self.cream).shadow(color: Color(red: 0.3, green: 0.2, blue: 0.12).opacity(0.2), radius: 6, y: 2))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                    .opacity(o.3 ? 1 : 0.45)
                }
                .buttonStyle(.plain).disabled(!o.3)
                .accessibilityIdentifier(o.4).accessibilityLabel(o.0)
                .transition(chipTransition(i))
            }
        } }
    }

    private func tap(_ item: HUDItem) {
        PlayerPresence.touch()
        frozenMode = mode
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { frozenMode = nil }
        let route = HUDMenu.perform(item, mode, care: care)
        switch route {
        case .picker(let k):
            if k == .food { withAnimation(Self.spring) { picker = picker == .food ? nil : .food; competeRow = false }; return }
            if k == .toy { withAnimation(Self.spring) { picker = picker == .toy ? nil : .toy; competeRow = false }; return }
            withAnimation(Self.spring) { picker = picker == .drink ? nil : .drink; competeRow = false }; return          // the picker always opens (Water is always its first card, even with no soda owned)
        case .competeChips: withAnimation(Self.spring) { competeRow.toggle(); trickRow = false; picker = nil }; return
        case .trickChips: withAnimation(Self.spring) { trickRow.toggle(); competeRow = false; picker = nil }; return
        case .bag(let tab, let who): openBag(tab, who)
        case .town(let t, let who): openTown(t, who)
        case .none: break
        }
        withAnimation(Self.spring) { open = false }
    }

    private func row(_ item: HUDItem, count: Int, index: Int) -> some View {
        let fromBottom = count - 1 - index          // 0 = nearest the main button
        let optionsOpen = (picker == .food && item == .feed) || (picker == .drink && item == .drink) || (picker == .toy && item == .play) || (trickRow && item == .tricks) || (competeRow && item == .compete)
        let on = HUDMenu.enabled(item, mode, care: care)
        let title = HUDMenu.title(item, mode, care: care)
        let reason = HUDMenu.disabledReason(item, mode, care: care)
        return Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
            tap(item)
        } label: {
            HStack(spacing: 10 * ms) {
                Text(title)
                    .jFont(16 * ms, .semibold)
                    .foregroundStyle(Self.brown)
                    .padding(.horizontal, 15 * ms).padding(.vertical, tight ? 5 : 8 * ms)
                    .background(Capsule().fill(Self.cream).shadow(color: Color(red: 0.3, green: 0.2, blue: 0.12).opacity(0.18), radius: 6, y: 2))
                Image(systemName: HUDMenu.symbol(item))
                    .font(.system(size: (tight ? 17 : 21 * ms), weight: .semibold))
                    .foregroundStyle(Self.brown)
                    .frame(width: iconSize, height: iconSize)
                    .background(Circle().fill(Self.cream).shadow(color: Color(red: 0.3, green: 0.2, blue: 0.12).opacity(0.22), radius: 7, y: 3))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                    .overlay { if optionsOpen { Circle().strokeBorder(FocusStyle.pink, lineWidth: 3) } }          // the row whose options are open keeps a pink ring, so the strip above reads as belonging to it
            }
            .opacity(on ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!on)
        .accessibilityIdentifier(item.rawValue)
        .tutorialTarget(item == .feed ? "feed" : (item == .come || item == .callAll) ? "come" : "row-\(item.rawValue)")
        .accessibilityLabel(HUDMenu.spokenLabel(item, mode, care: care))
        .accessibilityHint(reason ?? HUDMenu.extraHint(item, mode, care: care) ?? "")
        .accessibilityFocused($focusedRow, equals: item)
        // All five rows come and go together, each fading in place: no travel, no scale, no stagger, so a row is never half hidden behind the paw and the rows always land on the same spots.
        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.14)), removal: .opacity.animation(Self.fadeOut)))
    }

    /// The Jelbie's name capsule (individual mode), left of the paw. The cross lets go of the highlight.
    @ViewBuilder private var nameCapsule: some View {
        if case .individual(let id) = HUDMenu.mode(care), let name = care.jelly(id)?.name {          // (the live mode: a row's 0.7 s freeze must not keep the name up after the X)
            HStack(spacing: 6) {
                Text(name).jFont(15, .bold).foregroundStyle(Self.brown).lineLimit(1).truncationMode(.tail)          // the name gives way first; the buttons keep their size
                    .accessibilityIdentifier("hud-name")
                if care.profileEntryAvailable { ProfileEntryButton(name: name, identifier: "hud-profile") { openProfile(id) } }
                Button {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
                    frozenMode = mode          // the rows fade out still labelled for him, not as the group's Feed / Drink / Play ...
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { frozenMode = nil }
                    withAnimation(Self.spring) { care.clearHighlight(); picker = nil; competeRow = false; trickRow = false; open = false }          // the X lets go AND closes: no menu of any kind is left
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(Self.brown.opacity(0.6))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("hud-clear").accessibilityLabel("Let go of \(name)")
            }
            .padding(.leading, 14).padding(.trailing, 0).frame(minHeight: 44)
            .background(Capsule().fill(Self.cream).shadow(color: Color(red: 0.3, green: 0.2, blue: 0.12).opacity(0.22), radius: 7, y: 3))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
            .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
        }
    }

    private var mainButton: some View {
        var ring: Color? = nil
        var who: String? = nil
        if case .individual(let id) = mode, let j = care.jelly(id) {
            let t = JellyRoster.tint(j.character)
            ring = Color(red: Double(t.x), green: Double(t.y), blue: Double(t.z)); who = j.name
        }
        return HStack(spacing: 8) {
            nameCapsule
            Button {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
                quickOpen = false
                withAnimation(Self.spring) { open.toggle() }
            } label: {
                ZStack {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 29 * ms, weight: .semibold))
                        .opacity(open ? 0 : 1)
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .scaleEffect(open ? 0.4 : 1)
                    Image(systemName: "xmark")
                        .font(.system(size: 24 * ms, weight: .bold))
                        .opacity(open ? 1 : 0)
                        .rotationEffect(.degrees(open ? 0 : -90))
                        .scaleEffect(open ? 1 : 0.4)
                }
                .animation(Self.spring, value: open)          // (the heart <-> X turn keeps its spring)
                .foregroundStyle(Color.white)
                .frame(width: tight ? 58 : 72 * ms, height: tight ? 58 : 72 * ms)
                .contentShape(Circle())
                .overlay { if let ring { Circle().strokeBorder(ring, lineWidth: 3) } }
            }
            .buttonStyle(.plain)
            .hudGlassEffect(HUDGlass.pink, opaque: Color(red: 0.95, green: 0.38, blue: 0.56), in: .circle)
            .accessibilityIdentifier("care-menu")
            .tutorialTarget("care")
            .accessibilityLabel(who.map { open ? "Close \($0)'s menu" : "\($0)'s menu" } ?? (open ? "Close care menu" : "Care menu"))
            .accessibilityValue(open ? "expanded" : "collapsed")
            .accessibilityHint(who.map { "Shows care actions for \($0)" } ?? "Shows care actions for everyone")
            .accessibilityAction(.escape) { withAnimation(Self.spring) { open = false } }
            .accessibilityShowsLargeContentViewer { Label(who.map { "\($0)'s menu" } ?? "Care menu", systemImage: "heart.fill") }
            .keyboardShortcut("p", modifiers: .command)
        }
        .animation(Self.spring, value: who)
    }
}

// MARK: - Focus mode UI

/// The pastel palette of the focus-mode UI (cream #FFF8F1, pink #E98AA4, brown #5a3324).
enum FocusStyle {
    static let cream = Color(red: 1.0, green: 0.973, blue: 0.945)
    static let pink = Color(red: 0.914, green: 0.541, blue: 0.643)
    static let brown = Color(red: 0.353, green: 0.2, blue: 0.141)
    static let shadow = Color(red: 0.3, green: 0.2, blue: 0.12)
}

/// "Let Bob go": the only way out of focus mode (top-left).
struct ReleaseButton: View {
    var name: String? = nil          // the Jelbie in the close-up (nil = more than one: "them")
    let action: () -> Void
    var title: String { name.map { "Let \($0) go" } ?? "Let them go" }
    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
            action()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .bold))
                Text(title)
                    .jFont(16, .semibold)
            }
            .foregroundStyle(FocusStyle.brown)
            .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .hudFrost(in: .capsule)
        .accessibilityIdentifier("focus-release")
        .tutorialTarget("release")
        .accessibilityLabel(title)
        .accessibilityHint("Goes back to the room")
        .keyboardShortcut(.escape, modifiers: [])
    }
}

/// "Cancel": calls a running group action off (walking to the spots, a group serving, a group bedtime walk). Same cream pill as "Let them go", bottom centre.
struct CancelPill: View {
    let action: () -> Void
    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
            action()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                Text("Cancel").jFont(16, .semibold)
            }
            .foregroundStyle(FocusStyle.brown)
            .padding(.horizontal, 18).padding(.vertical, 10).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .hudFrost(in: .capsule)
        .accessibilityIdentifier("cancel-action")
        .accessibilityLabel("Cancel")
        .accessibilityHint("Stops this and lets everyone roam")
        .keyboardShortcut(.escape, modifiers: [])
    }
}

/// An empty 0 x 0 spacer in the close-up's bottom stack (it held the first-time cuddle tip, now removed; the owner learns cuddling in the walkthrough). Kept so the dock's layout is unchanged.
struct FocusHint: View {
    var body: some View { Color.clear.frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true) }
}

/// An icon button inside a shared glass capsule (no disc of its own): 44 pt wide x 44 pt tall hit target.
struct HUDGlassIcon: View {
    let systemName: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(CareMenu.brown)
                .frame(width: 48, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: systemName) }
    }
}


/// Where the room's top-left panels (Sound, Siri & Lock Screen) stand. iPhone: top left under the pills, as always. iPad: drawn at iPad size through `.padCard` (UI/PadFit.swift), top left under the pills;
/// upright it ends above the left rail, sideways it stands to the RIGHT of the rail (so it can use the whole height); it never reaches the heart; it scrolls inside when even scale 1 does not fit.
struct HomePanelSlot: ViewModifier {
    /// The home room has the left rail and the scaled pills; the park, camp and café have neither (`rail: false`, `top` = their pill row, `edge` = their side margin, `trailing` = the café's right side).
    var rail = true
    var top: CGFloat? = nil
    var edge: CGFloat = 16
    var trailing = false
    func body(content: Content) -> some View {
        if HUDLayout.isPad {
            GeometryReader { g in
                let win = CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
                let ps = HUDLayout.padScale(size: win)          // the rail's scale (it follows HUDLayout.padScale, with or without a later change to it)
                let landscape = win.width > win.height
                let leading: CGFloat = rail ? (landscape ? 16 + HUDTuning.railWidth * ps + 12 : 16) : edge
                let top: CGFloat = self.top ?? max(52, (8 + 46 * ps + 6).rounded())          // under the (scaled) top-left pills
                let bottom: CGFloat = rail && !landscape ? 8 + HUDTuning.railCapsuleHeight * ps + 12 : 8
                content
                    .padCard(window: win, free: CGSize(width: g.size.width - leading - 16, height: g.size.height - top - bottom), maxShare: CGSize(width: 0.5, height: 1), scrolls: true, trailing: trailing)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trailing ? .topTrailing : .topLeading)
                    .padding(trailing ? .trailing : .leading, leading).padding(.top, top).padding(.bottom, bottom)
            }
        } else {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trailing ? .topTrailing : .topLeading)
                .padding(trailing ? .trailing : .leading, edge).padding(.top, top ?? 52).padding(.bottom, 8)
        }
    }
}
extension View {
    func homePanelSlot(rail: Bool = true, top: CGFloat? = nil, edge: CGFloat = 16, trailing: Bool = false) -> some View { modifier(HomePanelSlot(rail: rail, top: top, edge: edge, trailing: trailing)) }
}
