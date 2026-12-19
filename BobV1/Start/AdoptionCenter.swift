//
//  AdoptionCenter.swift
//  The species picker: a full-screen, swipeable page per species (Blue, Lemon Drop, Taro, Matcha) with the real 3D Jelbie on a round
//  pedestal, a card with About / Moves, and the big button. Used for the first Jelbie of a new game (free) and for adopting more later
//  (Drops via AdoptionPrice; any species, duplicates included, until the room holds 3). Then the naming step and the welcome home.
//  The layout follows the design boards (440 x 956 pt): everything is placed in that space and scaled to the screen. Landscape: the stage on the
//  left, the header + card + button on the right (the same blocks, scaled).
//  Content: SpeciesInfo.swift. Backdrop / pedestal: PickerBackdrop.swift. Camera orbit: PickerCamera.swift.
//  Species page -> "Pick your <species>" -> PICK page (three Jelbies of the species side by side, each with its own personality, stats, favourite snack and a slight colour
//  shade: JellyTraits.swift) -> naming -> bring home. The same flow serves the free first gift and the Jelly Spring.
//  Simulator-only capture flags: -PickerPage 0...7 (picker order; 4...7 = Teddy, Pearl, Panda, Opal with -PickerMode more), -PickerTab 0...1, -PickerMode more,
//  -PickerStep species|pick|name, -PickerCandidate 0...2, -PickerEmote <n> (the species' n-th emote, every 4 s, instead of the random loop; species/naming steps).
//

import SwiftUI
import UIKit

enum PickerTab: Int, CaseIterable {
    case about, moves
    var title: String { ["About", "Special Moves"][rawValue] }
}

/// What the player chose: StartFlow.bringHome gives him his instance id.
struct AdoptionResult {
    let species: Int
    let name: String
    /// The colour shade he was shown (nil = the classic colour).
    let variant: JellyVariant?
    /// His personality, jars and favourite snack.
    let traits: JellyTraits?
}

extension JellyPersonality {
    /// The gentle in-place move or face the pick page shows while the player looks.
    var emote: StageMove {
        switch self {
        case .bouncy: return .idle(.bounce)
        case .cuddly: return .idle(.sway)
        case .curious: return .idle(.look)
        case .sleepy: return .idle(.stretch)
        case .giggly, .brave: return .face(.excited)
        case .gentle: return .face(.hopeful)
        case .cheeky: return .hop          // (front-facing: the tail idle turns the body away from the camera)
        case .sunny: return .face(.excited)
        case .dreamy: return .idle(.stretch)
        case .zippy: return .idle(.bounce)
        case .chatty: return .idle(.look)
        case .fancy: return .idle(.sway)
        case .clumsy: return .hop
        case .snacky, .shy: return .face(.hopeful)
        }
    }
}

struct AdoptionCenter: View {
    let mode: StartFlow.AdoptMode
    var done: (AdoptionResult) -> Void
    var cancel: () -> Void

    enum Step { case species, pick, naming }
    @State private var step: Step
    private var naming: Bool { step == .naming }
    /// The three Jelbies of the shown species (pure function of species, `dayKey`, mode and how many are home): made when the pick page opens.
    @State private var candidates: [JellyCandidate]
    /// The picked candidate (left to right 0...2); the pick page opens on the middle one.
    @State private var picked: Int?
    /// Captured when the screen opens, so midnight cannot reshuffle the three.
    private let dayKey: Int
    /// A pick (or nothing yet) has been tapped: the chips stop breathing.
    @State private var tapped = false
    @State private var breathe = false
    /// Bumped once the camera preset is set, so the projected tap targets are read again.
    @State private var camEpoch = 0
    /// The three standing spots, cached when the pick step opens so the overlay and the stage agree.
    @State private var rowSpots: [SIMD2<Float>] = GameCamera.pickRowSpots(count: JellyRoster.previewSlots)
    @State private var page: Int
    @State private var tab: PickerTab = .about
    /// Where the controls and titles are on screen: the backdrop's bubbles keep away from them.
    @State private var keepClear: [CGRect] = []
    /// The Spring's page-dot tab (Classics / Critters / Fades / Gems / Shinies; SpringTabs.swift). Always the tab of the current page unless the player just tapped another one.
    @State private var spTab: SpringTab
    /// The Tricks tab's highlighted row: the one the player tapped last (the first until then); back to the first on a new page.
    @State private var selectedMove = 0
    @State private var musicTask: Task<Void, Never>?
    @State private var name = ""
    @State private var celebrating = false
    @State private var wallet = DropsWallet()
    /// The Full Game page, opened by the locked button (its own screen: FullGamePage.swift).
    @State private var fullGameRequest = false
    @State private var fullGameOpen = false
    /// Real-money side of the specials (StoreKit 2): what is owned, the App Store's prices, pending purchases.
    private let store = SpringStore.shared
    @State private var home: [Int]
    /// Who is at Jelmiko Camp (JellyCamp): counts for names and for the twin check, and for the price once home is full.
    @State private var camp: [Int]
    @State private var ready = false
    @State private var slideX: CGFloat = 0
    @State private var slideO: Double = 1
    @State private var paging = false
    /// Bumped on every page change; a stage's onReady is honoured only while its generation is still the current one.
    @State private var pageGen = 0
    /// Jelly Spring (mode .more) only: the branded loading cover, up until the first Jelbie is ready.
    @State private var coverUp: Bool
    @State private var stageModel: MelonModel?
    @State private var camera = PickerCamera()
    @State private var lastDrag: CGSize = .zero
    @State private var pinching = false
    @State private var emoteTask: Task<Void, Never>?
    @FocusState private var nameFocused: Bool
    /// iPad only: true when the keyboard's end frame, in window coordinates, overlaps the window by more than a shortcut bar's height.
    private static func padKeyboardCoversWindow(_ n: Notification) -> Bool {
        guard let screenFrame = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) else { return true }
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
        guard let window else { return screenFrame.height > 120 }
        let inWindow = window.convert(screenFrame, from: window.screen.coordinateSpace)
        let overlap = inWindow.intersection(window.bounds)
        return !overlap.isNull && overlap.height > 120
    }

    /// True while the software keyboard is up (the naming step then re-lays-out above it).
    @State private var kbUp = false
    @Environment(\.dynamicTypeSize) private var dts
    @Environment(\.accessibilityReduceMotion) private var reduceMotionEnv

    init(mode: StartFlow.AdoptMode, done: @escaping (AdoptionResult) -> Void, cancel: @escaping () -> Void) {
        self.mode = mode; self.done = done; self.cancel = cancel
        let day = JellyVariantBook.dayKey()
        dayKey = day
        let h = mode == .first ? [] : JellyRoster.savedIDs()
        _home = State(initialValue: h)
        let c = mode == .first ? [] : JellyCamp.load(home: h)
        _camp = State(initialValue: c)
        _coverUp = State(initialValue: mode == .more)
        let homeSpecies = h.map(JellyRoster.species)          // `h` holds INSTANCE ids; the pages are species
        var start = mode == .first ? 0 : (Self.pageList(mode).firstIndex { !homeSpecies.contains($0) } ?? 0)
        var t = PickerTab.about
        #if targetEnvironment(simulator)
        let d = UserDefaults.standard
        if d.object(forKey: "PickerPage") != nil { start = min(max(d.integer(forKey: "PickerPage"), 0), Self.pageList(mode).count - 1) }
        if d.object(forKey: "PickerTab") != nil { t = PickerTab(rawValue: min(max(d.integer(forKey: "PickerTab"), 0), 1)) ?? .about }
        #endif
        var step0 = Step.species
        var pick0: Int?
        #if targetEnvironment(simulator)
        if let s = d.string(forKey: "PickerStep") { step0 = s == "pick" ? .pick : s == "name" ? .naming : .species }
        if d.object(forKey: "PickerCandidate") != nil { pick0 = min(max(d.integer(forKey: "PickerCandidate"), 0), 2) }
        #endif
        _page = State(initialValue: start); _tab = State(initialValue: t)
        _spTab = State(initialValue: SpeciesInfo.springTab(of: Self.pageList(mode)[start]))
        let species = Self.pageList(mode)[start]
        let cands = step0 == .species ? [] : Self.makeCandidates(mode: mode, species: species, dayKey: day, home: h, camp: c)
        _step = State(initialValue: step0)
        _candidates = State(initialValue: cands)
        _picked = State(initialValue: step0 == .species ? nil : (pick0 ?? 1))
        switch step0 {
        case .species: Self.setSinglePreview(species: species, variant: nil)
        case .pick: Self.setRowPreviews(cands)
        case .naming: Self.setSinglePreview(species: species, variant: cands[pick0 ?? 1].variant)
        }
    }

    /// The three Jelbies of `species` for this screen: classic colours for the free first gift and the special species.
    static func makeCandidates(mode: StartFlow.AdoptMode, species: Int, dayKey: Int, home: [Int], camp: [Int] = []) -> [JellyCandidate] {
        let owned = (home + camp).filter { JellyRoster.species($0) == species }.count
        let live = mode == .more && dayKey == JellyVariantBook.dayKey()          // the real Spring today: a rare colour lasts 24 h from the first sighting (RareOffers)
        return JellyCandidates.make(species: species, dayKey: dayKey, classic: mode == .first || SpeciesInfo.of(species).isSpecial, owned: owned, rare: live ? .some(RareOffers.offer(species: species)) : nil)
    }
    /// The scratch ids the stage draws are recoloured before the stage body is built (read when its actors are made): a preview never recolours an owned Jelbie.
    static func setRowPreviews(_ c: [JellyCandidate]) {
        JellyVariants.clearPreviews()
        for x in c { JellyVariants.setPreview(x.previewID, x.variant) }
    }
    static func setSinglePreview(species: Int, variant: JellyVariant?) {
        JellyVariants.clearPreviews()
        JellyVariants.setPreview(JellyRoster.previewID(species), variant)
    }

    private var reduce: Bool { reduceMotionEnv || A11ySettings.shared.reduceMotion }
    /// The species pages of this screen: the four starters, plus Teddy, Pearl, Panda and Opal when adopting more (not the free first gift).
    /// The pages of a mode: the Spring shows every look; the free first gift shows the four starters and Berry (the strawberry, the rare Classic that is not in the opening film: owner 12-13, "a special skin they get in the free version").
    static func pageList(_ mode: StartFlow.AdoptMode) -> [Int] { mode == .more ? SpeciesInfo.pages(includingSpecial: true) : SpeciesInfo.pages(includingSpecial: false) + [JellyRoster.berryID] }
    /// The Full Game is not owned: the Spring still shows everything, but every buy / adopt button is the one "Unlock Full Game" button (the free game keeps ONE Jelmiko, Store/FullGame.swift).
    private var locked: Bool { mode == .more && !store.hasFullGame }
    private var order: [Int] { Self.pageList(mode) }
    private var info: SpeciesInfo { SpeciesInfo.of(order[page]) }
    /// The tabs on offer (Jelly Spring only; the Welcome first pick has none) and whether the strip shows (two or more tabs).
    private var springTabList: [(tab: SpringTab, pages: [Int])] { mode == .more ? SpeciesInfo.springTabs(pages: order) : [] }
    /// A tab with more than 9 pages keeps its dots on ONE sideways-scrolling row.
    private var dotsScroll: Bool { tabsOn && dotPages.count > 9 }
    private var tabsOn: Bool { springTabList.count > 1 }
    /// The page indices the dots show: the current tab's pages (Jelly Spring), or every page (Welcome pick: unchanged).
    private var dotPages: [Int] { tabsOn ? (springTabList.first { $0.tab == spTab }?.pages ?? Array(order.indices)) : Array(order.indices) }
    private var look: SpeciesLook { info.look }
    private var pick: Int { info.character }
    /// The picked candidate of the pick / naming step.
    private var pickedCand: JellyCandidate? { picked.flatMap { candidates.indices.contains($0) ? candidates[$0] : nil } }
    /// What this candidate costs (nil = the room is full): the rare colour (the Spring's rare mutation on a lucky day) is the only one that costs more.
    private func price(for c: JellyCandidate) -> Int? {
        if mode == .first { return 0 }
        let coins = AdoptionPrice.next(home: home.count, camp: camp.count, rare: c.variant?.rare == true, special: info.isSpecial, species: info.character)
        return SpringStates.adoptPrice(coins: coins, owned: owns)          // a special the player owns (bought with money) is free whenever there is room; the coin prices themselves never change
    }
    /// This page's special is already the player's (StoreKit entitlement): adopting it costs 0 coins.
    private var owns: Bool { mode == .more && info.isSpecial && store.owns(info.character) }
    private var price: Int? { pickedCand.flatMap { price(for: $0) } }
    /// Affordable and room for one more (the price is nil when the room is full). Owning the species already is fine: duplicates are allowed.
    private func canAdopt(_ c: JellyCandidate) -> Bool { price(for: c).map { $0 <= wallet.count } ?? false }
    private var canAdopt: Bool { pickedCand.map { canAdopt($0) } ?? false }
    /// The name he is given when the field is left empty: the species name, or "Teddy 2" when a Teddy is already home.
    /// Every name already in use: home and Camp.
    private var taken: [String] { (home + camp).map(JellyRoster.nameOf) }
    private var suggested: String { JellyRoster.suggestedName(species: pick, taken: taken) }

    var body: some View {
        GeometryReader { geo in
            let landscape = HUDLayout.isPad ? HUDLayout.isLandscape(vsc: .regular, size: geo.size) : geo.size.width > geo.size.height
            ZStack {
                PickerBackdrop(top: look.top, bottom: look.bottom, calm: reduce, rayOriginY: landscape ? 0.45 : 0.38, keepClear: keepClear)
                    .animation(.easeInOut(duration: reduce ? 0.2 : 0.55), value: page)
                Group {
                    if bigText { flowLayout(geo.size, insets: geo.safeAreaInsets) } else if landscape { if Self.padMargin(geo.size) > 0, step == .pick, !naming { padPickLandscapeLayout(geo.size) } else if Self.padMargin(geo.size) > 0, !(naming && kbUp) { padLandscapeLayout(geo.size) } else { landscapeLayout(geo.size) } } else if Self.padMargin(geo.size) > 0, step == .species { padPortraitLayout(geo.size) } else if Self.padMargin(geo.size) > 0, step == .pick { padPickPortraitLayout(geo.size) } else { portraitLayout(geo.size) }
                    if HUDLayout.isPad, mode == .more, !landscape, !bigText {          // iPad portrait: the coin pill sits in the top-right corner, clear of the title and the status bar
                        dropsPill.padding(.top, Self.padPillTop).padding(.trailing, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    }
                }
                .accessibilityHidden(coverUp)
                if mode == .more, step == .species, !coverUp, !celebrating { TipAnchor("spring", delay: 0.5) }          // the first-time tip (the Jelly Spring, never the new game's first pick)
                if coverUp { springCover(geo.size, landscape: landscape, insets: geo.safeAreaInsets).transition(.opacity).zIndex(5) }
                if celebrating { celebration(geo.size, landscape: landscape, bottomInset: max(geo.safeAreaInsets.bottom, Self.windowBottomInset)) }
            }
            .contentShape(Rectangle())
            .gesture(swipe)
            .onChange(of: geo.size, initial: true) { _, sz in TipWindowHost.springSlot = Self.tipSlot(sz, landscape: landscape, bigText: bigText) }
            .onPreferenceChange(PickerKeepClearKey.self) { keepClear = $0.filter { $0.width > 1 && $0.height > 1 } }
        }
        // Only the container (status bar / home indicator) is ignored: the keyboard still shrinks the space, so the naming step lifts above it.
        .ignoresSafeArea(.container)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { n in
            // iPad: the hardware-keyboard shortcut bar is small, a floating keyboard is small and off the bottom. Decide from how much of the window
            // the keyboard frame (screen coordinates, converted to window coordinates) actually covers; iPhone logic unchanged.
            withAnimation(.easeOut(duration: 0.2)) { kbUp = !HUDLayout.isPad || Self.padKeyboardCoversWindow(n) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in withAnimation(.easeOut(duration: 0.2)) { kbUp = false } }
        .task { await runCover() }
        .onAppear {
            FrameLog.mark("picker-appear")
            camera.reduceMotion = reduce
            if step == .pick { rowSpots = GameCamera.pickRowSpots(count: JellyRoster.previewSlots); camera.setRow(species: pick) } else if step == .naming { camera.setNaming() } else { camera.setSpecies(pick); camera.engage() }
            camEpoch += 1
            if !reduce { withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { breathe = true } }
            musicTask = Task { @MainActor in          // the picker's own calm loop (AudioHub.pickerMusic: fades in over 1.5 s, under the opening's underscore going out); a beat after the first frames so the hub's start never hitches them
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                AudioHub.shared.pickerMusic(true)
            }
        }
        .onDisappear {
            TipWindowHost.springSlot = nil
            musicTask?.cancel(); AudioHub.shared.pickerMusic(false)          // (a no-op when the room has already taken the music over)
            camera.release(); emoteTask?.cancel(); JellyVariants.clearPreviews()
            for s in 0..<JellyRoster.knownCount { for k in 0..<JellyRoster.previewSlots { StartFlow.resetCharacterState(JellyRoster.previewID(species: s, slot: k)) } }          // scratch preview ids never keep anything
        }
        #if targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SpringCaptureTap"))) { n in          // capture aid (simulator only): the harness presses the same buttons a finger would
            switch n.userInfo?["what"] as? String {
            case "coin": if step == .pick, canAdopt { ctaAction() }
            case "owned": if step == .pick, owns, canAdopt { ctaAction() }
            case "bring": if naming { bringHome() }
            case "pick": if step == .species { toPick() }
            case "about": tab = .about
            case "tricks": tab = .moves
            case "move0", "move1", "move2":
                if let k = (n.userInfo?["what"] as? String).flatMap({ Int($0.dropFirst(4)) }), tab == .moves, info.moves.indices.contains(k) { playTapped(k, info.moves[k]) }
            default: break
            }
        }
        #endif
        .task { if mode == .more, store.fullGameProduct == nil { await store.loadProducts() } }          // (offline at launch: ask again when the Spring opens)
        .accessibilityHidden(fullGameOpen)
        .overlay { FullGameHost(request: $fullGameRequest, isOpen: $fullGameOpen, onClosed: handBackCamera) }
        .accessibilityIdentifier("adoption-center")
    }

    /// The Full Game page's host lets the shared orbit camera go (PhotoCam) a moment after it closes (FullGameHost.restoreGlobals); this puts the Spring's own camera back for the step it is on, or the Jelmiko comes back too big.
    private func handBackCamera() {
        if step == .pick { camera.setRow(species: pick) } else if step == .naming { camera.setNaming() } else { camera.setSpecies(pick); camera.engage() }
    }

    // MARK: layouts (design space 440 x 956)

    /// Larger text than the default: the fixed design canvas cannot hold it, so the page becomes a scrolling column (see flowLayout).
    private var bigText: Bool { dts > .large }
    /// Design-space size that is 44 pt on screen at canvas scale `u` (so small controls keep a 44 pt touch target).
    /// The small grey label above a fact (4.5 : 1 on the tile's pale fill).
    private static let labelInk = Color(hex: 0x6F5F52)
    private func hitMin(_ u: CGFloat) -> CGFloat { max(44, 44 / max(u, 0.1)) }
    /// Design-space font size that is at least `real` pt on screen at canvas scale `u` (the phone canvas is drawn at 0.7 on an SE, so a 12 pt design label would be 8.4 pt).
    private func fs(_ base: CGFloat, real: CGFloat, _ u: CGFloat) -> CGFloat { max(base, real / max(u, 0.1)) }

    /// No fixed cap any more (it was 1.3 on an iPad-sized window and left a small Jelmiko in wide empty margins): the scale is whatever the measured window allows,
    /// and the 3D stage stays sharp because `stageBlock` draws it at the bigger size (see there), not as a stretched small picture.
    private static func padCap(_ size: CGSize) -> CGFloat { .greatestFiniteMagnitude }

    /// iPad windows (short side over 600): the outer margin the design rules ask for, M = min(40, max(24, 3 % of the width)); the scale is computed from the window minus it. Phones and small windows: 0 (unchanged).
    private static func padMargin(_ size: CGSize) -> CGFloat { HUDLayout.isPad && min(size.width, size.height) > 600 ? min(40, max(24, size.width * 0.03)) : 0 }

    /// iPad: where the Spring's first-visit tip card may stand (window points; its bottom edge is the slot's bottom): clear of every control. Upright: over the stage, 12 above the info card.
    /// Sideways: under the stage in the left pane, below the "Drag to Spin" pill row. nil on iPhone, small windows and large text (the card keeps its own place).
    static func tipSlot(_ size: CGSize, landscape: Bool, bigText: Bool) -> CGRect? {
        guard padMargin(size) > 0, !bigText else { return nil }
        if landscape {
            let L = padLand(size, landH: headerHeight(more: true, rows: 1, tabs: true), pick: false)
            return CGRect(x: L.m, y: 0, width: L.pane, height: L.stageY + 426 * L.us - 8)          // (above the "Drag to Spin" pill row: 426 design units down the stage)
        }
        let P = padPort(size)
        return CGRect(x: 0, y: 0, width: size.width, height: (P.cardY + P.top) * P.u - 12)
    }

    /// iPad: the coin pill's distance from the top edge (the window ignores the safe area, and the iPad status bar is ~24 pt).
    private static let padPillTop: CGFloat = 40

    /// Jelly Spring: keeps the loading cover up for at least 0.6 s and until the first Jelbie is ready (6 s at the latest), then fades it out.
    private func runCover() async {
        guard coverUp else { return }
        let start = Date()
        while !Task.isCancelled {
            let e = Date().timeIntervalSince(start)
            if (ready && e >= 0.6) || e >= 6 { break }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.35)) { coverUp = false }
    }

    /// Where the real close button sits (screen points, canvas scale for its size), so the cover's copy lands exactly on it.
    private func coverClose(_ size: CGSize, landscape: Bool, insets: EdgeInsets) -> (center: CGPoint, u: CGFloat) {
        if bigText { return (CGPoint(x: 16 + 22 + max(0, (size.width - 592) / 2), y: max(insets.top, 20) + 6 + 22), 1) }
        if landscape {
            let us = min((size.width - 2 * Self.padMargin(size)) / 2 / 440, (size.height - 8) / 470, Self.padCap(size)), s = min(1, us)
            return (CGPoint(x: 6 + 42 * s, y: 88 * s), s)
        }
        if Self.padMargin(size) > 0 { let P = Self.padPort(size); return (CGPoint(x: 40 * P.u, y: 48 * P.u), P.u) }          // (the wide iPad page: its close button is at 18, 26 on the page's own canvas)
        let u = min((size.width - 2 * Self.padMargin(size)) / 440, size.height / 956, Self.padCap(size))
        return (CGPoint(x: (size.width - 440 * u) / 2 + 42 * u, y: 88 * u), u)
    }

    /// The branded cover over the Jelly Spring page while the first Jelbie builds: backdrop, overline, big title, bouncing jelly dots, tagline.
    private func springCover(_ size: CGSize, landscape: Bool, insets: EdgeInsets) -> some View {
        let c = coverClose(size, landscape: landscape, insets: insets)
        return ZStack {
            PickerBackdrop(top: look.top, bottom: look.bottom, calm: reduce, rayOriginY: 0.42).ignoresSafeArea()
                .contentShape(Rectangle()).onTapGesture { }
            VStack(spacing: 14) {
                Text("THE JELLY SPRING").font(SK.font(13, .heavy)).tracking(2.2).foregroundStyle(look.onPage.opacity(0.78))
                Text("Jelly Spring").font(SK.font(56, .black)).foregroundStyle(look.onPage).lineLimit(1).minimumScaleFactor(0.5)
                if reduce { ProgressView().tint(look.onPage.opacity(0.6)).controlSize(.large).frame(height: 40) }
                else { SpringLoaderDots(colors: order.map { SpeciesInfo.of($0).look.dot }).frame(height: 40) }
                Text("Every Jelmiko here is happy to meet you.").font(SK.font(13, .semibold)).foregroundStyle(look.onPage.opacity(0.72))
                    .lineLimit(3).minimumScaleFactor(0.8).multilineTextAlignment(.center).padding(.horizontal, 36)
            }
            .padding(.horizontal, 20)
            .accessibilityElement(children: .ignore).accessibilityLabel("Opening the Jelly Spring")
            roundButton("xmark", label: "Close", id: "adopt-cover-close", u: c.u) { cancel() }
                .scaleEffect(c.u).position(c.center)
        }
        .onAppear { AccessibilityNotification.Announcement("Opening the Jelly Spring").post() }
    }

    private func portraitLayout(_ size: CGSize) -> some View {
        // Naming with the keyboard up: the canvas keeps its width scale, drops the header, shrinks the Jelbie and stacks the name card and
        // the button right under it, so both sit above the keyboard.
        let compact = naming && kbUp
        let u = compact ? min(size.width / 440, 1.2) : min((size.width - 2 * Self.padMargin(size)) / 440, size.height / 956, Self.padCap(size))
        let h = size.height / u                                   // visible design height
        let su = min(0.7, max(0, h - 352) / 470)
        let showStage = !compact || su >= 0.25
        let stageS: CGFloat = compact ? su : 1
        let padNaming = HUDLayout.isPad && naming && !compact          // iPad naming step: a snug card with the button right under it (no empty lower half)
        let cardH: CGFloat = compact ? Self.nameCardCompactH : naming ? (HUDLayout.isPad ? Self.padNameCardH : Self.nameCardH) : step == .pick ? Self.pickCardTallH : 252          // the naming card is snug: prompt, field, idea chips
        let pickTight = step == .pick && !naming && !compact          // the pick page: stage, card and button are one tight group (card 20 below the pedestal, button 16 below the card)
        let pickCardY: CGFloat = 862 - 16 - Self.pickCardTallH, pickStageY: CGFloat = pickCardY - 20 - Self.pickStageBottom - (HUDLayout.isPad ? 0 : h >= 900 ? Self.pickStageLiftTall : Self.pickStageLift)          // bottom-anchored: the button stays where it always was, the spare height sits between the header and the stage
        let cardY: CGFloat = compact ? 108 + (showStage ? 470 * su : 0) : pickTight ? pickCardY : naming && !padNaming ? 849 - Self.nameCardH : 849 - cardH          // (phone: its bottom stays where the tall card's was, right over the button)
        let ctaY: CGFloat = compact ? cardY + cardH + 6 : pickTight ? 862 : padNaming ? cardY + cardH + 16 : 862
        let canvasH: CGFloat = compact ? h : 956
        // iPad in a very tall window: the spare height is split above and below the content (the corner buttons stay put)
        let padDy: CGFloat = HUDLayout.isPad && !compact ? max(0, size.height - 956 * u) / 2 / u : 0
        return ZStack(alignment: .topLeading) {
            Group {
            stageBlock(u, fit: compact ? 1 : headFit).scaleEffect(stageS, anchor: .top).scaleEffect(HUDLayout.isPad && pickTight ? 1.2 : HUDLayout.isPad && padNaming ? 1.15 : 1, anchor: UnitPoint(x: 0.5, y: (pickTight ? Self.pickStageBottom : 430) / 470)).offset(y: (compact ? 100 : pickTight ? pickStageY : padNaming ? 170 : 130) - (compact ? 0 : celebrationLift(size, landscape: false) / u)).animation(.easeOut(duration: 0.25), value: celebrating).opacity(showStage ? 1 : 0).allowsHitTesting(showStage)
            headerBlock(u).frame(width: 440).offset(y: 70).opacity(compact ? 0 : 1).allowsHitTesting(!compact)
            sheetCard(u, height: cardH).frame(width: 408, height: cardH).offset(x: 16, y: cardY)
            cta(u).frame(width: 400, height: 68).offset(x: 20, y: ctaY)
            }.offset(y: padDy)
            topBar(pill: !HUDLayout.isPad, u: u)
        }
        .frame(width: 440, height: canvasH, alignment: .topLeading)
        .scaleEffect(u, anchor: .topLeading)
        .frame(width: 440 * u, height: canvasH * u, alignment: .topLeading)
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    /// The naming card's design height (prompt, field, the "Ideas:" row) and its keyboard-up compact height.
    /// The pick page's card: the species card plus two lines under the jars saying why they matter.
    private static let pickCardTallH: CGFloat = 274          // the portrait card (a second row of tiles)
    private static let pickCardH: CGFloat = 206          // (title, line, one row of two tiles; the jars stay on Profile > Condition)
    /// Where the pedestal under the three ends inside the stage block (design units); the pick card sits 20 below it.
    /// The spare height is split evenly: this much of it goes between the pedestal and the card (the rest stays between the title and the stage).
    private static let pickStageLift: CGFloat = 54
    private static let pickStageLiftTall: CGFloat = 24          // (a tall phone such as the Pro Max: the stage sits 30 units lower, so the band under the pedestal matches the small phone's)
    private static let pickStageBottom: CGFloat = 385
    private static let nameCardH: CGFloat = 220, nameCardCompactH: CGFloat = 192
    /// iPad: the naming card is as tall as its content (26 + prompt 23...46 + 14 + field 56 + 14 + ideas 36 = 169...192) plus a little, so nothing hangs empty under "Ideas".
    private static let padNameCardH: CGFloat = 196

    /// iPad sideways (window short side over 600): the two panes, in window points. Right column = the header, card and button (440 design units wide, scale `ur`), its card's right edge on W - M,
    /// centred vertically and with the same top on every step; left pane = what is left (W - 2M - G - card), the stage scaled to fill its width (species / naming: design span 22...418, the arrows
    /// move in to 22 and 374; pick page: span 10...430).
    struct PadLand {
        var m: CGFloat, ur: CGFloat, cardW: CGFloat, pane: CGFloat, us: CGFloat, stageX: CGFloat, stageY: CGFloat, colX: CGFloat, colY: CGFloat, colH: CGFloat
    }
    static func padLand(_ size: CGSize, landH: CGFloat, pick: Bool, naming: Bool = false) -> PadLand {
        let m = padMargin(size), g: CGFloat = size.width >= 1200 ? 24 : 16
        let colH = landH + 252 + 68 + 12
        // the pick page's three-Jelmiko row is width-bound, so its card column is capped at scale 1.2 on the large iPads, 1 on the mini (the card keeps its design width, so nothing can truncate) and the stage pane gets the rest
        let ur = min((size.width - 2 * m) * 0.58 / 440, (size.height - 2 * m) / colH, pick ? (size.width >= 1200 ? 1.7 : 1.4) : .infinity)
        let cardW = 408 * ur
        let pane = size.width - 2 * m - g - cardW
        // naming: no arrows, so the span is the platform and a little (55...385) and the Jelmiko grows again, up to the window's height
        let x0: CGFloat = pick ? 10 : naming ? 60 : 22, span: CGFloat = pick ? 420 : naming ? 320 : 396
        let us = naming ? pane / span : min(pane / span, (size.height - 2 * m) / 470)          // (naming: only what is seen has to fit the height, and it does)
        // the stage is placed so what is SEEN (head top to pedestal / pill bottom; the centre of that, in design units, was read off the pictures: species 297, pick 282, naming 283) is centred in the window
        let seenMid: CGFloat = pick ? 282 : naming ? 283 : 297
        return PadLand(m: m, ur: ur, cardW: cardW, pane: pane, us: us,
                       stageX: m + (pane - span * us) / 2 - x0 * us, stageY: size.height / 2 - seenMid * us,
                       colX: size.width - m - 424 * ur, colY: (size.height - colH * ur) / 2, colH: colH)
    }

    /// iPad sideways: see `PadLand`. The title block starts on the same line on every step; the stage fills the left pane.
    /// The adoption moment's line and sparkles. A phone on its side: one line in the left (Jelmiko) column just under the pedestal. An iPad on its side (the two-pane layout): the same, in that layout's own
    /// stage pane (the stage block's place and scale come from `padLand`), at the iPad card scale, so it never reaches the naming card. Everything else: the middle of the window.
    private func celebration(_ size: CGSize, landscape: Bool, bottomInset: CGFloat) -> some View {
        let toCamp = celebrationToCamp
        guard let spot = celebrationSpotNow(size, landscape: landscape), let f = celebrationFitNow(size, landscape: landscape) else {
            return Celebration(name: name, toCamp: toCamp).transition(.opacity)          // (large text and small iPad windows: the middle of the window, as it was)
        }
        return Celebration(name: name, toCamp: toCamp, stageWidth: spot.stageWidth, captionY: f.centreY, captionX: spot.cx, captionW: spot.width).transition(.opacity)
    }

    private var celebrationToCamp: Bool { mode != .first && SpringStates.goesToCamp(home: home.count, camp: camp.count) }
    private func celebrationSpotNow(_ size: CGSize, landscape: Bool) -> CelebrationSpot? {
        guard !bigText else { return nil }
        let rows = dotsScroll ? 1 : Self.dotRows(dotPages.count).count
        return Self.celebrationSpot(size, landscape: landscape, landH: Self.headerHeight(more: mode == .more, rows: rows, tabs: tabsOn), naming: naming, bottomInset: Self.windowBottomInset)
    }
    private func celebrationFitNow(_ size: CGSize, landscape: Bool) -> CelebrationFit? {
        guard let spot = celebrationSpotNow(size, landscape: landscape) else { return nil }
        return Self.celebrationFit(spot, text: SpringStates.celebrationText(name: name, toCamp: celebrationToCamp), scale: HUDLayout.padCardScale(size: HUDLayout.padWindowSize))
    }
    /// How far the stage moves up while the adoption line shows (0 when the line already has its room, and for large text / small iPad windows).
    private func celebrationLift(_ size: CGSize, landscape: Bool) -> CGFloat {
        celebrating ? celebrationFitNow(size, landscape: landscape)?.lift ?? 0 : 0
    }

    /// Where the adoption line has to fit: the pedestal's centre x, the room it may take sideways (centred on the pedestal, 16 pt from the window's sides and from the neighbouring column), the pedestal's lowest drawn edge, and the edge under the line
    /// (upright: the name card's top; sideways: the bottom safe edge, 16 pt clear of it). Window points, the stage not lifted. nil = no placed line (the caller keeps the middle of the window).
    struct CelebrationSpot: Equatable { var cx: CGFloat; var width: CGFloat; var stageWidth: CGFloat?; var pedestalBottom: CGFloat; var obstacleEdge: CGFloat; var gapBelow: CGFloat }
    struct CelebrationFit: Equatable { var fit: Celebration.Fit; var lift: CGFloat; var centreY: CGFloat }
    static let celebrationGapAbove: CGFloat = 8
    static func celebrationSpot(_ size: CGSize, landscape: Bool, landH: CGFloat, naming: Bool, bottomInset: CGFloat) -> CelebrationSpot? {
        let ped = PickerPedestal.stageBottom, cx0 = PickerPedestal.stageCentreX
        if landscape {
            if HUDLayout.isPad {
                guard padMargin(size) > 0 else { return nil }
                let L = padLand(size, landH: landH, pick: false, naming: naming)
                let cx = L.stageX + cx0 * L.us
                return CelebrationSpot(cx: cx, width: 2 * min(cx - 16, L.colX - 16 - cx), stageWidth: 2 * cx, pedestalBottom: L.stageY + ped * L.us, obstacleEdge: size.height - max(bottomInset, 0), gapBelow: 16)
            }
            let half = size.width / 2, us = min(half / 440, (size.height - 8) / 470)
            return CelebrationSpot(cx: half / 2, width: half - 32, stageWidth: half, pedestalBottom: (size.height - 470 * us) / 2 + ped * us, obstacleEdge: size.height - max(bottomInset, 0), gapBelow: 16)
        }
        let m = padMargin(size)
        let u = min((size.width - 2 * m) / 440, size.height / 956, padCap(size))
        let padNaming = HUDLayout.isPad && naming
        let padDy: CGFloat = HUDLayout.isPad ? max(0, size.height - 956 * u) / 2 / u : 0
        let stageY: CGFloat = padNaming ? 170 : 130, cardY: CGFloat = padNaming ? 849 - padNameCardH : 849 - nameCardH
        return CelebrationSpot(cx: size.width / 2, width: size.width - 32, stageWidth: nil, pedestalBottom: (padDy + stageY + ped) * u, obstacleEdge: (padDy + cardY) * u, gapBelow: 8)
    }
    /// The type, the lift and the centre line: 8 pt clear under the pedestal, 8 / 16 pt clear above the next thing, the stage lifted by whatever is missing.
    static func celebrationFit(_ spot: CelebrationSpot, text: String, scale: CGFloat) -> CelebrationFit {
        let f = Celebration.fit(text: text, width: spot.width, scale: scale)
        let lift = max(0, f.height + celebrationGapAbove + spot.gapBelow - (spot.obstacleEdge - spot.pedestalBottom))
        let top = spot.pedestalBottom - lift + celebrationGapAbove, bottom = spot.obstacleEdge - spot.gapBelow
        return CelebrationFit(fit: f, lift: lift, centreY: (top + bottom) / 2)
    }

    private func padLandscapeLayout(_ size: CGSize) -> some View {
        let rows = dotsScroll ? 1 : Self.dotRows(dotPages.count).count
        let landH = Self.headerHeight(more: mode == .more, rows: rows, tabs: tabsOn)
        let pick = step == .pick
        let headH = step == .species ? landH : min(landH, 150)          // (no tabs / dots on the pick and naming steps: the card moves up under the title, the title keeps its place)
        let L = Self.padLand(size, landH: landH, pick: pick, naming: naming)
        let cardH: CGFloat = naming ? Self.padNameCardH : pick ? Self.pickCardTallH : 252          // (the pick card shows its second row, the Signature, as upright does)
        // the pick page's column (its scale is width-bound, so it is short): the spare height goes into the gap under the title, so title + card + button fill about 88 % of the window's height; card and button stay together
        let gap: CGFloat = pick ? max(6, 6 + (0.88 * size.height / L.ur - (headH + cardH + 68 + 12))) : 6
        let colH = headH + cardH + 68 + 12 + (gap - 6)          // this step's own column, centred top to bottom (the species page is the tallest)
        let colY = (size.height - colH * L.ur) / 2
        return ZStack(alignment: .topLeading) {
            stageBlock(L.us, tight: !pick).frame(width: 440, height: 470, alignment: .topLeading)
                .scaleEffect(L.us, anchor: .topLeading).frame(width: 440 * L.us, height: 470 * L.us, alignment: .topLeading)
                .offset(x: L.stageX, y: L.stageY - celebrationLift(size, landscape: true)).animation(.easeOut(duration: 0.25), value: celebrating)
            topBar(pill: false, u: 1).frame(width: 440, height: 130, alignment: .topLeading).offset(x: 6)
            VStack(spacing: 6) {
                headerBlock(L.ur).frame(width: 440, height: headH, alignment: .top).padding(.bottom, gap - 6)
                sheetCard(L.ur, height: cardH).frame(width: 408, height: cardH)
                cta(L.ur).frame(width: 400, height: 68)
            }
            .frame(width: 440, height: colH, alignment: .top)
            .scaleEffect(L.ur, anchor: .topLeading).frame(width: 440 * L.ur, height: colH * L.ur, alignment: .topLeading)
            .offset(x: L.colX, y: colY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .overlay(alignment: .topTrailing) { if mode == .more { dropsPill.padding(.top, Self.padPillTop).padding(.trailing, 24) } }
    }

    /// iPad upright species page (the Jelly Spring and the welcome pick; window short side over 600). The phone canvas (440 x 956) scaled to the window's HEIGHT left a column 61 % of the width
    /// in the middle with bands either side. Here the canvas is as wide as the window (`w` design units, scale `u`): the tabs, the About / Special Moves card and the buy button run wide (the card is
    /// capped at 640 design units, as the cash Spring's is), the title block starts higher (no phone status-bar gap), and the stage grows by `sg` about the line the tallest heads touch (the pedestal
    /// moves down, the heads stay under the dots), so the Jelmiko is bigger and the stack still fits the window's height.
    struct PadPort {
        var u: CGFloat, w: CGFloat, h: CGFloat, top: CGFloat, sg: CGFloat, cw: CGFloat, hdrTop: CGFloat, stageY: CGFloat, cardY: CGFloat, ctaY: CGFloat, ctaH: CGFloat
    }
    static let padPortSG: CGFloat = 1.15
    static func padPort(_ size: CGSize) -> PadPort {
        let sg = padPortSG
        let hdrTop: CGFloat = 30, stageY = hdrTop + 60, ctaH: CGFloat = 75
        let cardY = stageY + 133 + (456 - 133) * sg + 11          // (stage block local y 133 = the tallest heads' line, 456 = the "Drag to Spin" pill's bottom; the card sits 11 under it)
        let need = cardY + 252 + 13 + ctaH + 24
        let u = min((size.width - 2 * padMargin(size)) / 440, size.height / need)
        let w = size.width / u, h = size.height / u
        return PadPort(u: u, w: w, h: h, top: max(0, h - need) / 2, sg: sg, cw: min(w - 48, 640), hdrTop: hdrTop, stageY: stageY, cardY: cardY, ctaY: cardY + 252 + 13, ctaH: ctaH)
    }
    /// `headFit` for the grown stage: Matcha's antennas (the one head that reaches the dots) keep 12 units under them after the `sg` scale about local y 133.
    private func padHeadFit(sg: CGFloat) -> CGFloat {
        guard step == .species, let rise = Self.headRise[info.character] else { return 1 }
        let rows = dotsScroll ? 1 : Self.dotRows(dotPages.count).count
        let dotsBottomL = Self.dotsCenterY(rows: rows, tabs: tabsOn) + CGFloat(max(rows, 1)) * Self.dotCell / 2 - 60          // (the stage block's top is 60 under the title block's)
        return min(1, max(0.6, (352 - 133 - (dotsBottomL + 12 - 133) / sg) / rise))
    }

    private func padPortraitLayout(_ size: CGSize) -> some View {
        let P = Self.padPort(size), u = P.u
        let x = { (width: CGFloat) -> CGFloat in (P.w - width) / 2 }
        return ZStack(alignment: .topLeading) {
            Group {
                stageBlock(u * P.sg, fit: padHeadFit(sg: P.sg)).scaleEffect(P.sg, anchor: UnitPoint(x: 0.5, y: 133 / 470)).offset(x: x(440), y: P.stageY)
                headerBlockView(compact: false, u: u, tabsWidth: P.cw - 8).frame(width: 440).offset(x: x(440), y: P.hdrTop)
                sheetCard(u, height: 252, width: P.cw).frame(width: P.cw, height: 252).offset(x: x(P.cw), y: P.cardY)
                cta(u, width: P.cw - 8, big: true).frame(width: P.cw - 8, height: P.ctaH).offset(x: x(P.cw - 8), y: P.ctaY)
            }.offset(y: P.top)
            roundButton(backSymbol, label: backLabel, id: "adopt-back", u: u) { goBack() }.offset(x: 18, y: 26)          // (near the coin pill's line, 24 pt in from the side like the pill, clear of the status bar's clock)
        }
        .frame(width: P.w, height: P.h, alignment: .topLeading)
        .scaleEffect(u, anchor: .topLeading)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// iPad upright pick step (welcome gift and Spring): the stage, card and button fill the window's width instead of the phone canvas's 61 %. One canvas as wide as the window (`w` design units, scale `u`);
    /// the three-Jelmiko stage grows by `sg` about the pedestal's bottom so the platform spans about 87 % of the width, the card and button run 88 % wide, and the scale is the one that makes the stack fill the height.
    struct PadPick { var u: CGFloat, w: CGFloat, h: CGFloat, top: CGFloat, sg: CGFloat, cw: CGFloat, hdrTop: CGFloat, stageY: CGFloat, cardY: CGFloat, ctaY: CGFloat, ctaH: CGFloat }
    static func padPick(_ size: CGSize) -> PadPick {
        let hdrTop: CGFloat = 24, seenTop: CGFloat = 150, ctaH: CGFloat = 72, seenH: CGFloat = pickStageBottom - 185
        let fixedH = seenTop + 20 + pickCardTallH + 16 + ctaH + 24
        let frac: CGFloat = 0.87
        // u * (fixedH + seenH * sg) = H with sg = frac * W / (420 u)  =>  u = (H - seenH * frac * W / 420) / fixedH
        var u = (size.height - seenH * frac * size.width / 420) / fixedH
        u = max(0.5, min(u, (size.width - 2 * padMargin(size)) / 440))
        let sg = max(1, frac * size.width / (420 * u))
        let w = size.width / u, h = size.height / u
        let need = fixedH + seenH * sg
        let cardY = seenTop + seenH * sg + 20
        return PadPick(u: u, w: w, h: h, top: max(0, h - need) / 2, sg: sg, cw: min(w - 24, 0.88 * w), hdrTop: hdrTop,
                       stageY: seenTop - (pickStageBottom - seenH * sg), cardY: cardY, ctaY: cardY + pickCardTallH + 16, ctaH: ctaH)
    }

    private func padPickPortraitLayout(_ size: CGSize) -> some View {
        let P = Self.padPick(size), u = P.u
        let x = { (width: CGFloat) -> CGFloat in (P.w - width) / 2 }
        return ZStack(alignment: .topLeading) {
            Group {
                stageBlock(u * P.sg).scaleEffect(P.sg, anchor: UnitPoint(x: 0.5, y: Self.pickStageBottom / 470)).offset(x: x(440), y: P.stageY)
                headerBlock(u).frame(width: 440).offset(x: x(440), y: P.hdrTop)
                sheetCard(u, height: Self.pickCardTallH, width: P.cw).frame(width: P.cw, height: Self.pickCardTallH).offset(x: x(P.cw), y: P.cardY)
                cta(u, width: P.cw - 8, big: true).frame(width: P.cw - 8, height: P.ctaH).offset(x: x(P.cw - 8), y: P.ctaY)
            }.offset(y: P.top)
            roundButton(backSymbol, label: backLabel, id: "adopt-back", u: u) { goBack() }.offset(x: 18, y: 26)
        }
        .frame(width: P.w, height: P.h, alignment: .topLeading)
        .scaleEffect(u, anchor: .topLeading)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// iPad sideways pick step, stacked: the back button and the compact title at the top, the stage across about 90 % of the width, then one wide card (title + blurb left, the four tiles in a row) and the button at the card's width.
    struct PadPickLand { var u: CGFloat, w: CGFloat, h: CGFloat, top: CGFloat, sg: CGFloat, cw: CGFloat, stageY: CGFloat, cardY: CGFloat, ctaY: CGFloat, cardH: CGFloat, ctaH: CGFloat }
    static func padPickLand(_ size: CGSize) -> PadPickLand {
        let seenTop: CGFloat = 136, cardH: CGFloat = 120, ctaH: CGFloat = 68, seenH: CGFloat = pickStageBottom - 185
        let fixedH = seenTop + 14 + cardH + 12 + ctaH + 16
        let frac: CGFloat = 0.9
        var u = (size.height - seenH * frac * size.width / 420) / fixedH
        u = max(0.5, min(u, (size.width - 2 * padMargin(size)) / 440))
        let sg = max(1, frac * size.width / (420 * u))
        let w = size.width / u, h = size.height / u
        let need = fixedH + seenH * sg
        let cardY = seenTop + seenH * sg + 14
        return PadPickLand(u: u, w: w, h: h, top: max(0, h - need) / 2, sg: sg, cw: 0.9 * w, stageY: seenTop - (pickStageBottom - seenH * sg), cardY: cardY, ctaY: cardY + cardH + 12, cardH: cardH, ctaH: ctaH)
    }

    private func padPickLandscapeLayout(_ size: CGSize) -> some View {
        let P = Self.padPickLand(size), u = P.u
        let x = { (width: CGFloat) -> CGFloat in (P.w - width) / 2 }
        return ZStack(alignment: .topLeading) {
            Group {
                stageBlock(u * P.sg).scaleEffect(P.sg, anchor: UnitPoint(x: 0.5, y: Self.pickStageBottom / 470)).offset(x: x(440), y: P.stageY)
                headerBlock(u).frame(width: 440).offset(x: x(440), y: 4)
                sheetCard(u, height: P.cardH, width: P.cw).frame(width: P.cw, height: P.cardH).offset(x: x(P.cw), y: P.cardY)
                cta(u, width: P.cw, big: true).frame(width: P.cw, height: P.ctaH).offset(x: x(P.cw), y: P.ctaY)
            }.offset(y: P.top)
            roundButton(backSymbol, label: backLabel, id: "adopt-back", u: u) { goBack() }.offset(x: 14, y: 30)
        }
        .frame(width: P.w, height: P.h, alignment: .topLeading)
        .scaleEffect(u, anchor: .topLeading)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// The key window's bottom safe inset (the home indicator; the screen's own proxy reads 0 here because the page ignores the safe area).
    private static var windowBottomInset: CGFloat {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }?.safeAreaInsets.bottom ?? 0
    }

    /// Clear space kept above and below the sideways iPhone's right column: the larger of the window's own top / bottom safe inset and 6 pt.
    private static var slimEdge: CGFloat {
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
        return max(6, w?.safeAreaInsets.bottom ?? 0, w?.safeAreaInsets.top ?? 0)
    }

    private func landscapeLayout(_ size: CGSize) -> some View {
        let half = size.width / 2
        let mh = (size.width - 2 * Self.padMargin(size)) / 2          // half of the window inside its margins (= half on a phone)
        let cap = Self.padCap(size)          // iPad-sized windows only; iPhone unchanged
        let us = min(mh / 440, (size.height - 8) / 470, cap)
        let rowX: CGFloat = 0
        let landH = Self.headerHeight(more: mode == .more, rows: dotsScroll ? 1 : Self.dotRows(dotPages.count).count, tabs: tabsOn)
        let edgeL: CGFloat = HUDLayout.isPad ? 6 : max(20, Self.slimEdge)          // an iPhone on its side: 20 pt of clear floor under the button (the home-bar strip is not part of the page)
        let gapN: CGFloat = HUDLayout.isPad ? 6 : 18          // card to button: at least 12 pt on screen
        let ur = min((mh - 20) / 440, (size.height - 2 * edgeL) / (naming ? landH + Self.nameCardH + 68 + 2 * gapN : step == .pick ? landH + Self.pickCardH + 68 + 2 * gapN : 500 + rowX), cap)
        let compact = naming && kbUp
        let compactH = Self.nameCardCompactH + 6 + 68
        let uc = min((mh - 20) / 440, (size.height - 8) / compactH, cap)  // name card + button only, above the keyboard
        return HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                stageBlock(us, bottomRowHidden: celebrating && !HUDLayout.isPad).frame(width: 440, height: 470, alignment: .topLeading)
                    .scaleEffect(us, anchor: .topLeading).frame(width: 440 * us, height: 470 * us, alignment: .topLeading)
                    .frame(width: half, height: size.height, alignment: .center)
                    .offset(y: -celebrationLift(size, landscape: true))          // (the line needs its own clear row under the pedestal)
                    .animation(.easeOut(duration: 0.25), value: celebrating)
                topBar(pill: false, u: min(1, us)).frame(width: 440, height: 130, alignment: .topLeading).scaleEffect(min(1, us), anchor: .topLeading)
                    .frame(width: half, height: 60, alignment: .topLeading).padding(.leading, 6).frame(width: half, height: size.height, alignment: .topLeading)
                // iPhone landscape: the coin pill sits in the stage column's top-right corner, so it can never meet the centred title column
                if mode == .more, !HUDLayout.isPad { dropsPillCompact.padding(.top, 10).padding(.trailing, 12).frame(width: half, height: size.height, alignment: .topTrailing) }
            }
            .frame(width: half, height: size.height)
            VStack(spacing: 0) {
                if compact {
                    VStack(spacing: 6) {
                        sheetCard(uc, height: Self.nameCardCompactH).frame(width: 408, height: Self.nameCardCompactH)
                        cta(uc).frame(width: 400, height: 68)
                    }
                    .frame(width: 440, height: compactH, alignment: .top)
                    .scaleEffect(uc, anchor: .top)
                    .frame(width: 440 * uc, height: compactH * uc, alignment: .top)
                } else {
                    let slim = !HUDLayout.isPad && step == .species          // the sideways iPhone's species page: the compact title block, the parts summed (nothing is cut by the bottom edge)
                    let rows = dotsScroll ? 1 : Self.dotRows(dotPages.count).count
                    let headH: CGFloat = slim ? Self.compactHeaderHeight(rows: rows, tabs: tabsOn) : landH, cardH: CGFloat = naming ? Self.nameCardH : step == .pick ? Self.pickCardH : 252, ctaH: CGFloat = 68, gap: CGFloat = slim ? 20 : gapN
                    let colH: CGFloat = naming || step == .pick || slim ? headH + cardH + ctaH + gap * 2 : 500 + rowX          // naming: the sum of the stacked parts (a snug card, the column centred), so it cannot clip
                    let urS = slim ? min((mh - 20) / 440, (size.height - 2 * edgeL) / colH, cap) : ur
                    VStack(spacing: gap) {
                        headerBlockView(compact: slim, u: urS).frame(width: 440, height: headH, alignment: .top)
                        sheetCard(urS, height: cardH).frame(width: 408, height: cardH)
                        cta(urS).frame(width: 400, height: ctaH)
                    }
                    .frame(width: 440, height: colH, alignment: .top)
                    .scaleEffect(urS, anchor: .top)
                    .frame(width: 440 * urS, height: colH * urS, alignment: .top)
                }
            }
            .frame(width: half, height: size.height)
        }
        .overlay(alignment: .topTrailing) { if mode == .more, HUDLayout.isPad { dropsPill.padding(.top, Self.padPillTop).padding(.trailing, 24) } }
    }

    // MARK: large-text layout (Dynamic Type above Large)

    /// The same blocks as one scrolling column that grows with the text: back button, header, the Jelbie, the card, the button. The naming step
    /// scrolls the field and the button into view above the keyboard.
    private func flowLayout(_ size: CGSize, insets: EdgeInsets) -> some View {
        let ss = min(0.75, (min(size.width, 560) - 32) / 440)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        roundButton(backSymbol, label: backLabel, id: "adopt-back") { goBack() }
                        Spacer(minLength: 8)
                        if mode == .more { dropsPill }
                    }
                    if !naming { flowHeader(width: min(size.width, 560) - 32).pickerKeepClear() }
                    stageBlock(1, chips: false).frame(width: 440, height: 470, alignment: .topLeading)
                        .scaleEffect(ss, anchor: .topLeading).frame(width: 440 * ss, height: 470 * ss, alignment: .topLeading)
                        .frame(height: naming && kbUp ? 0 : 470 * ss).clipped().opacity(naming && kbUp ? 0 : 1)
                    if step == .pick { candidateRow.pickerKeepClear() }
                    if step == .species {
                        HStack {
                            roundButton("chevron.left", label: "Previous Jelmiko") { step(-1) }
                            Spacer()
                            roundButton("chevron.right", label: "Next Jelmiko") { step(1) }
                        }
                    }
                    flowCard.pickerKeepClear()
                    flowCTA.pickerKeepClear().id("flow-cta")
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 16).padding(.top, max(insets.top, 20) + 6).padding(.bottom, max(insets.bottom, 0) + 24)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            #if targetEnvironment(simulator)
            .task { if UserDefaults.standard.bool(forKey: "PickerScrollEnd") { try? await Task.sleep(nanoseconds: 2_500_000_000); proxy.scrollTo("flow-cta", anchor: .bottom) } }          // capture aid
            #endif
            .onChange(of: naming) { _, on in if on { scrollToButton(proxy) } }
            .onChange(of: kbUp) { _, up in if up && naming { scrollToButton(proxy) } }
        }
    }

    private func scrollToButton(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("flow-cta", anchor: .bottom) }
        }
    }

    private func flowHeader(width: CGFloat) -> some View {
        VStack(spacing: 6) {
            Text(mode == .first ? "THE SPRING'S WELCOME GIFT" : "THE JELLY SPRING").font(SK.font(13, .heavy)).tracking(2.6).foregroundStyle(look.onPage.opacity(0.78))
            Text(info.name).font(SK.font(52, .black)).foregroundStyle(look.onPage).minimumScaleFactor(0.5)
            Text(epithetLine).font(SK.font(17.5, .semibold)).foregroundStyle(look.onPage.opacity(0.85))
            if mode == .more { roomLine.pickerKeepClear() }
            TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let glowing = Self.glowingSpecies(order, mode: mode, now: ctx.date)
            let dp = dotPages
            VStack(spacing: 4) {          // (as many rows as the width needs: 21 pt per dot here, the same balanced split as the canvas dots)
                if tabsOn { springTabStrip(height: 30, font: 13, u: 1).frame(maxWidth: 400).padding(.bottom, 2) }
                ForEach(Array(Self.dotRows(dp.count, perRow: max(1, Int((width + 4) / 25))).enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 4) {
                        ForEach(row, id: \.self) { k in
                            let i = dp[k]
                            Circle().fill(SpeciesInfo.of(order[i]).look.dot).frame(width: i == page ? 15 : 11, height: i == page ? 15 : 11)
                                .padding(3).background(Circle().fill(Color.white))
                                .background { if glowing.contains(order[i]) { RareDotGlow(reduce: reduce, phase: Double(i), current: i == page) } }
                        }
                    }
                }
            }
            }
            .padding(.top, 6)
            .opacity(step == .species ? 1 : 0)
            .accessibilityHidden(true)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(headerLabel)
        .accessibilityHint(step == .species ? "Swipe up or down to change Jelmiko" : "")
        .accessibilityAddTraits(.isHeader)
        .accessibilityAdjustableAction { dir in
            guard step == .species else { return }
            switch dir { case .increment: step(1); case .decrement: step(-1); @unknown default: break }
        }
    }

    private var flowCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if naming {
                Text(namingPrompt).font(SK.font(19, .black)).foregroundStyle(SK.ink).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                nameField(1)
                ideasRow(1)
            } else if step == .pick {
                flowPick
            } else {
                flowTabs
                switch tab {
                case .about: flowAbout
                case .moves: flowMoves
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(look.card).shadow(color: look.glow.opacity(0.22), radius: 6, y: 3))
    }

    private var flowTabs: some View {
        HStack(spacing: 0) {
            ForEach(PickerTab.allCases, id: \.rawValue) { t in
                Button { AudioHub.shared.uiTap(); withAnimation(.easeOut(duration: 0.18)) { tab = t } } label: {
                    Text(t.title).font(SK.font(16, tab == t ? .heavy : .bold)).foregroundStyle(tab == t ? SK.ink : SK.ink.opacity(0.62))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(tab == t ? look.tabFill : Color.clear))
                        .overlay(Capsule().strokeBorder(tab == t ? look.tabLine : Color.clear, lineWidth: 1.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(tab == t ? .isSelected : []).accessibilityIdentifier("picker-tab-\(t.title.lowercased())")
            }
        }
        .padding(3).background(Capsule().fill(SK.ink.opacity(0.06)))
    }

    private var flowAbout: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(info.about).font(SK.font(16, .medium)).foregroundStyle(SK.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            flowTile("Best at", dot: SpeciesInfo.jarNames.firstIndex(of: info.bestAt).map { Self.jarColor($0) }, value: info.bestAt)
            flowTile("Signature", dot: nil, value: info.signature)
            flowTile("Loves", dot: nil, value: info.loves)
        }
    }

    private func flowTile(_ title: String, dot: Color?, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(SK.font(12.5, .bold)).foregroundStyle(Self.labelInk)
            HStack(spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 13, height: 13) }
                Text(value).font(SK.font(19, .black)).foregroundStyle(SK.ink)
            }
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(SK.ink.opacity(0.055)))
        .accessibilityElement(children: .combine)
    }

    private var flowMoves: some View {
        VStack(spacing: 8) {
            ForEach(Array(info.moves.enumerated()), id: \.element.id) { k, m in
                let on = k == selectedMove
                Button { playTapped(k, m) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: m.icon).font(.system(size: 16, weight: .bold)).foregroundStyle(SK.ink)
                            .frame(width: 38, height: 38).background(Circle().fill(on ? Color.white : SK.ink.opacity(0.07)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.title).font(SK.font(19, .black)).foregroundStyle(SK.ink)
                            Text(m.subtitle).font(SK.font(15, .semibold)).foregroundStyle(SK.ink.opacity(0.8))
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "play.fill").font(.system(size: 13, weight: .black)).foregroundStyle(SK.cream)
                            .frame(width: 36, height: 36).background(Circle().fill(SK.ink))
                            .frame(width: 44, height: 44)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(on ? look.rowHi : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Play \(m.title)").accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("picker-move-\(k)")
            }
        }
    }

    private var flowCTA: some View {
        Group {
            if naming { flowCtaButton(Text(namingText), enabled: true, id: "adopt-bring-home") { bringHome() } }
            else if locked { flowCtaButton(unlockLabel(1), enabled: unlockEnabled, id: "adopt-unlock") { unlockTapped() } }
            else { flowCtaButton(ctaLabel(1), enabled: ctaEnabled, id: ctaID) { ctaAction() } }
        }
    }

    /// The big dark-brown pill, growing with the text instead of clipping it.
    private func flowCtaButton<T: View>(_ title: T, enabled: Bool, id: String, _ action: @escaping () -> Void) -> some View {
        Button { AudioHub.shared.uiTap(); action() } label: {
            title.font(SK.font(21, .black)).foregroundStyle(SK.cream).multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 16).padding(.vertical, 14).frame(maxWidth: .infinity, minHeight: 63)
                .background(Capsule().fill(SK.ink))
                .background(Capsule().fill(Color(hex: 0x2E1E12)).offset(y: 5))
                .padding(.bottom, 5)
                .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain).disabled(!enabled).accessibilityIdentifier(id)
    }

    // MARK: top bar and header

    /// Back / close at the top left; the Drops pill at the top right when adopting more.
    private func topBar(pill: Bool = true, u: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            roundButton(backSymbol, label: backLabel, id: "adopt-back", u: u) { goBack() }
            .offset(x: 20, y: 66)
            if mode == .more && pill { dropsPillCompact.position(x: 440 - 14 - Self.compactPillW / 2, y: 88) }
        }
        .frame(width: 440, height: 130, alignment: .topLeading)
    }

    /// The Drops balance: a white pill with the blue drop (top right when adopting more).
    private var dropsPill: some View {
        HStack(spacing: 7) {
            JellyCoinIcon(size: 28)
            Text(wallet.count.formatted()).font(SK.font(22, .black)).foregroundStyle(SK.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 14).frame(minWidth: 100, minHeight: 40)
        .background(Capsule().fill(Color.white).shadow(color: look.glow.opacity(0.25), radius: 6, y: 2))
        .fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel("\(wallet.count) JellyCoins").accessibilityIdentifier("drops-pill")
        .pickerKeepClear()
    }

    /// Width of the compact top-row pill in canvas points: its left edge (x 308) stays 10 pt clear of the overline's right edge (about x 298).
    private static let compactPillW: CGFloat = 118

    /// Portrait / landscape iPhone pill: coin 24, digits 19, padding 11, height 36, right-aligned in a 118-wide slot; the digits shrink instead of growing it.
    private var dropsPillCompact: some View {
        HStack(spacing: 6) {
            JellyCoinIcon(size: 24)
            Text(wallet.count.formatted()).font(SK.font(19, .black)).foregroundStyle(SK.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: Self.compactPillW - 22 - 24 - 6)
        }
        .padding(.horizontal, 11).frame(height: 36)
        .background(Capsule().fill(Color.white).shadow(color: look.glow.opacity(0.25), radius: 6, y: 2))
        .frame(width: Self.compactPillW, height: 36, alignment: .trailing)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(wallet.count) JellyCoins").accessibilityIdentifier("drops-pill")
        .pickerKeepClear()
    }

    private func roundButton(_ symbol: String, label: String, id: String? = nil, u: CGFloat = 1, _ action: @escaping () -> Void) -> some View {
        let d = hitMin(u)
        return Button { AudioHub.shared.uiTap(); action() } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(SK.ink)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.58)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
                .shadow(color: look.glow.opacity(0.25), radius: 6, y: 2)
                .frame(width: d, height: d)             // 44 pt on screen even when the canvas is scaled down
                .contentShape(Circle())
                .padding(-(d - 44) / 2)                 // the look and position stay as designed
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(id ?? "picker-btn")
        .pickerKeepClear()
    }

    /// Overline, name, epithet and the four colour dots (design: overline y 18, name y 61, epithet y 104, dots y 134 in this 150-high block).
    private func headerBlock(_ u: CGFloat) -> some View { headerBlockView(compact: false, u: u) }

    /// The sideways iPhone's right pane (12-10, owner: "that's too close ... ensure it all fits"): the same title block pulled up (no empty band above "THE JELLY SPRING"), airier between the tabs, the dots and the card.
    /// Design units: overline 9, name 42, epithet 82, tabs 104...132, dots 146...172 (one row), then the card 12 below, the button 12 under it.
    static func compactDotsTop(tabs: Bool) -> CGFloat { tabs ? 146 : 104 }
    static func compactHeaderHeight(rows: Int, tabs: Bool) -> CGFloat { compactDotsTop(tabs: tabs) + CGFloat(max(rows, 1)) * dotCell }

    private func headerBlockView(compact: Bool, u: CGFloat, tabsWidth: CGFloat? = nil) -> some View {
        let tabsTopY: CGFloat = compact ? 110 : Self.tabsTop
        return ZStack(alignment: .top) {
            Text(mode == .first ? "THE SPRING'S WELCOME GIFT" : "THE JELLY SPRING").font(SK.font(fs(13, real: 11.5, u), .heavy)).tracking(u < 0.9 ? 0.4 : 2.2).foregroundStyle(look.onPage.opacity(0.92))
                .fixedSize().pickerKeepClear().frame(height: 20).position(x: (mode == .more && !compact && !HUDLayout.isPad) ? 212 : 220, y: compact ? 9 : 18)
            // Only the name, epithet and Rare tag slide and fade with a swipe; the overline, dots and room line stay put.
            ZStack(alignment: .topLeading) {
                Text(info.name).font(SK.font(52, .black)).foregroundStyle(look.onPage).lineLimit(1).minimumScaleFactor(0.6).frame(width: 330, height: 60).pickerKeepClear().position(x: 220, y: compact ? 40 : 55)
                HStack(spacing: 8) {
                    Text(epithetLine).font(SK.font(17.5, .semibold)).foregroundStyle(look.onPage.opacity(0.94)).lineLimit(1).minimumScaleFactor(0.75)
                    if rareTagOn { SpringTag(kind: .rareFind, u: u) }          // beside the subtitle, clear of the Jelmiko
                    if owns, step != .naming { SpringTag(kind: .yours, u: u) }
                }
                .frame(width: 420, height: 28).background(Color.clear.frame(width: 300, height: 28).pickerKeepClear()).position(x: 220, y: compact ? 86 : (step == .pick ? 101 : (tabsOn ? 104 : 104)))
            }
            .frame(width: 440, height: 150, alignment: .topLeading)
            .offset(x: slideX * 0.4).opacity(slideO)
            TimelineView(.periodic(from: .now, by: 15)) { ctx in          // (re-asks every 15 s, so the glow ends on its own when the offer does)
                let glowing = Self.glowingSpecies(order, mode: mode, now: ctx.date)
                let dp = dotPages
                if dotsScroll {          // more than 9 in a tab: ONE sideways-scrolling row (never a second row), the current dot kept in view
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Self.dotGap) { ForEach(dp, id: \.self) { i in dotCell(i, glowing: glowing).id(i) } }.padding(.horizontal, 4)
                        }
                        .frame(width: Self.dotUsableWidth, height: Self.dotCell)
                        .onAppear { proxy.scrollTo(page, anchor: .center) }
                        .onChange(of: page) { _, p in withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(p, anchor: .center) } }
                        .onChange(of: spTab) { _, _ in proxy.scrollTo(page, anchor: .center) }
                    }
                } else {
                VStack(spacing: 0) {
                    ForEach(Array(Self.dotRows(dp.count).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: Self.dotGap) { ForEach(row, id: \.self) { k in dotCell(dp[k], glowing: glowing) } }
                    }
                }
                }
            }
            .pickerKeepClear(step == .species)
            .position(x: 221, y: compact ? Self.compactDotsTop(tabs: tabsOn) + CGFloat(max(dotsScroll ? 1 : Self.dotRows(dotPages.count).count, 1)) * Self.dotCell / 2 : Self.dotsCenterY(rows: dotsScroll ? 1 : Self.dotRows(dotPages.count).count, tabs: tabsOn))
            .opacity(step == .species ? 1 : 0).allowsHitTesting(step == .species)
            .accessibilityHidden(true)
        }
        .frame(width: 440, height: 150, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(headerLabel)
        .accessibilityHint(step == .species ? "Swipe up or down to change Jelmiko" : "")
        .accessibilityAddTraits(.isHeader)
        .accessibilityAdjustableAction { dir in
            guard step == .species else { return }
            switch dir { case .increment: step(1); case .decrement: step(-1); @unknown default: break }
        }
        .overlay(alignment: .topLeading) {          // (outside the header's one VoiceOver element, so each tab is its own button)
            if tabsOn { springTabStrip(height: Self.tabH, font: 13, u: u).frame(width: tabsWidth ?? (compact ? 424 : (u < 0.9 ? 412 : 400)), height: Self.tabH).offset(x: tabsWidth.map { (440 - $0) / 2 } ?? (compact ? 8 : (u < 0.9 ? 14 : 20)), y: tabsTopY).opacity(step == .species ? 1 : 0).allowsHitTesting(step == .species) }
        }
    }

    /// One page dot (design canvas): white ring, the colour, a rare glow, tap to jump.
    private func dotCell(_ i: Int, glowing: Set<Int>) -> some View {
        let s = SpeciesInfo.of(order[i])
        let on = i == page
        let rare = glowing.contains(order[i])
        return ZStack {
            if rare { RareDotGlow(reduce: reduce, phase: Double(i), current: on) }
            Circle().fill(Color.white).frame(width: on ? 24 : 17, height: on ? 24 : 17)
            if on { Circle().strokeBorder(s.look.dot.opacity(0.85), lineWidth: 1.5).frame(width: 24, height: 24) }
            Circle().fill(s.look.dot).frame(width: on ? 15 : 11, height: on ? 15 : 11)
        }
        .frame(width: Self.dotCell, height: Self.dotCell).contentShape(Circle())
        .zIndex(rare ? 1 : 0)
        .onTapGesture { jump(to: i) }
    }

    /// The small tab strip: Classics / Critters / Fades / Gems / Shinies (only those with a page), the current page's tab filled.
    // (The strip's text stops growing at 1.15x so the five words fit their pills at every text size; the default size is unchanged.)
    private func springTabStrip(height: CGFloat, font: CGFloat, u: CGFloat) -> some View {
        let grow = max(0, (hitMin(u) - height) / 2)          // the pills keep their look; the touch area is 44 pt on screen
        let tight = u < 0.9          // the smallest phones: each pill is as wide as its (bold) word plus about 6 pt on screen each side, 4.5 pt between pills; other screens keep five equal pills
        let padH = max(8, 8.3 / max(u, 0.1)), gapH = max(4, 4.5 / max(u, 0.1))
        return HStack(spacing: tight ? gapH : 4) {
            ForEach(springTabList, id: \.tab.rawValue) { entry in
                let on = entry.tab == spTab
                Button { selectSpringTab(entry.tab) } label: {
                    let f = JFont.scaled(fs(font, real: 11.5, u), on ? .heavy : .bold, cap: 1.15)
                    Group {
                        if tight {
                            ZStack {
                                Text(entry.tab.title).font(JFont.scaled(fs(font, real: 11.5, u), .heavy, cap: 1.15)).lineLimit(1).fixedSize().opacity(0).accessibilityHidden(true)          // (reserves the bold width: picking a tab never moves the row)
                                Text(entry.tab.title).font(f).lineLimit(1).fixedSize()
                            }
                            .foregroundStyle(SK.ink).padding(.horizontal, padH).frame(minHeight: height)
                        } else {
                            Text(entry.tab.title).font(f).foregroundStyle(SK.ink)
                                .lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal, 3)
                                .frame(maxWidth: .infinity, minHeight: height)
                        }
                    }
                    .background(Capsule().fill(on ? Color.white.opacity(0.92) : Color.white.opacity(0.58)))          // (dark text on a lighter pill: 4.5 : 1 on the dark backdrops too)
                    .padding(.vertical, grow).contentShape(Rectangle()).padding(.vertical, -grow)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(entry.tab.title), \(entry.pages.count) Jelmiko").accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("spring-tab-\(String(describing: entry.tab))")
            }
        }
        .frame(maxWidth: .infinity)
        .pickerKeepClear(step == .species)
    }

    /// Tapping a tab shows its dots and opens its first Jelmiko (the current one when it already lives there).
    private func selectSpringTab(_ t: SpringTab) {
        guard step == .species, t != spTab, let pages = springTabList.first(where: { $0.tab == t })?.pages else { return }
        AudioHub.shared.uiTap()
        withAnimation(.easeOut(duration: 0.18)) { spTab = t }
        if let first = pages.first { jump(to: first) }
    }

    /// Page dot geometry in the 440 pt design canvas (the canvas itself is scaled to the screen or half-screen, so rows that fit the canvas fit every iPhone, portrait and landscape).
    static let dotCell: CGFloat = 26, dotGap: CGFloat = 4, dotUsableWidth: CGFloat = 392
    /// The epithet line ends at y 118 in the header block (centre 104, 28 high); the dots start at least 7 pt under it, one row or two (the rows grow downward, never up into the text).
    static let epithetBottom: CGFloat = 118, dotsTop: CGFloat = 125
    /// The Spring's tab strip sits where the dots start (125), 28 high; the dots drop 34 to make room (only when the strip shows).
    static let tabsTop: CGFloat = 126, tabH: CGFloat = 28, tabsExtra: CGFloat = 38
    static func dotsCenterY(rows: Int, tabs: Bool = false) -> CGFloat { dotsTop + (tabs ? tabsExtra : 0) + CGFloat(max(rows, 1)) * dotCell / 2 }
    /// The header's design height: 150 for one row of dots, taller for a second (landscape stacks it in a column of this height).
    static func headerHeight(more: Bool, rows: Int, tabs: Bool = false) -> CGFloat { (more ? (rows > 1 ? 184 : 172) : 150) + (tabs ? tabsExtra : 0) }
    /// Does `species`' page dot glow? Only while its rare colour is on offer in the real Jelly Spring (RareOffers, the source the Spring's "Rare" candidate and the notice use); the free first gift never sells one.
    static func dotGlows(species: Int, mode: StartFlow.AdoptMode, now: Date = Date(), calendar: Calendar = .current, _ d: UserDefaults = .standard) -> Bool {
        mode == .more && RareOffers.offer(species: species, now: now, calendar: calendar, d) != nil
    }
    static func glowingSpecies(_ order: [Int], mode: StartFlow.AdoptMode, now: Date = Date()) -> Set<Int> { Set(order.filter { dotGlows(species: $0, mode: mode, now: now) }) }
    /// How many dots one row holds (13 at 30 pt pitch).
    static var dotsPerRow: Int { Int((dotUsableWidth + dotGap) / (dotCell + dotGap)) }
    /// The width of a row of `count` dots.
    static func dotRowWidth(_ count: Int) -> CGFloat { count == 0 ? 0 : CGFloat(count) * dotCell + CGFloat(count - 1) * dotGap }
    /// The page dots in rows: one row while it fits, otherwise as few rows as needed with the dots shared out evenly (25 pages: 13 + 12; 16: 8 + 8). No id list anywhere: any count lays itself out.
    static func dotRows(_ n: Int, perRow: Int = AdoptionCenter.dotsPerRow) -> [[Int]] {
        guard n > perRow, perRow > 0 else { return [Array(0..<max(n, 0))] }
        let k = (n + perRow - 1) / perRow
        var rows: [[Int]] = [], at = 0
        for r in 0..<k {
            let len = n / k + (r < n % k ? 1 : 0)          // (the first rows take the extra one: 13 + 12)
            rows.append(Array(at..<at + len)); at += len
        }
        return rows
    }
    /// The "Rare Find" tag shows for the top tier (7,000 coins), beside the subtitle.
    private var rareTagOn: Bool { JellyRoster.rareSpecies.contains(info.character) || mode == .more && info.isSpecial && AdoptionPrice.tierCoins(for: info.character) >= AdoptionPrice.rareSpecial }

    /// The still home-room status line (Jelly Spring only): how many Jelbies are home and how many more fit.
    private var roomText: String {
        SpringStates.roomText(home: home.count, camp: camp.count)          // "n/3 at home", "... · new one goes to Camp", "Home and Camp are full"
    }
    private var roomLine: some View {
        HStack(spacing: 5) {
            Image(systemName: "house.fill").font(.system(size: 12, weight: .bold))
            Text(roomText).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(SK.font(13, .semibold)).foregroundStyle(SK.ink.opacity(0.72)).multilineTextAlignment(.center)
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(Capsule().fill(SK.cream.opacity(0.85)))          // reads cleanly when a tall head feature (daisy, ears) rises behind it
        .accessibilityHidden(true)
    }

    /// The line under the big name: the species' epithet, or the pick page's question.
    private var epithetLine: String { step == .pick ? "Which One Will It Be?" : info.epithet }
    private var headerLabel: String {
        let lead = mode == .more ? "The Jelly Spring. \(roomText). Every Jelmiko here is happy to meet you. " : ""
        switch step {
        case .species: return "\(lead)\(info.name), \(info.epithet). Jelmiko \(page + 1) of \(order.count)"
        case .pick: return "\(lead)Pick one of three \(info.name)"
        case .naming: return "Naming your \(info.name)"
        }
    }
    private var namingPrompt: String { "What will you call your \(pickedCand.map { $0.traits.personality.title + " " } ?? "")\(info.name)?" }

    // MARK: stage (design box 440 x 470, origin at canvas y 130)

    /// The soft placeholder shows while the page's Jelbie(s) build (never under the loading cover).
    private var showPlaceholder: Bool { !ready && !coverUp }

    /// The scratch ids the stage draws: the single page and the naming step stand ONE Jelbie; the pick page stands the three side by side (stage slot 0 in the middle).
    private var stageRoster: [Int] {
        step == .pick ? (0..<JellyRoster.previewSlots).map { JellyRoster.previewID(species: pick, slot: $0) } : [JellyRoster.previewID(pick)]
    }
    private var ownedOfPick: Int { home.filter { JellyRoster.species($0) == pick }.count }
    private var stageID: String {
        switch step {
        case .species: return "single-\(pick)"
        case .pick: return "row-\(pick)-\(ownedOfPick)"
        case .naming: return "name-\(pick)-\(picked ?? 0)"
        }
    }

    /// Where the three bodies appear on the 420 x 420 stage view (by stage slot), from the same row and camera the stage draws.
    private var rowProjection: [GameCamera.RowProjection] {
        _ = camEpoch
        guard step == .pick else { return [] }
        return GameCamera.projectRow(spots: rowSpots)
    }
    /// Stage view (0...1) -> stage block design units: the view is 420 x 420 at (10, 46).
    private func dx(_ x: Float) -> CGFloat { 10 + 420 * CGFloat(x) }
    private func dy(_ y: Float) -> CGFloat { 46 + 420 * CGFloat(y) }

    /// The pedestal (one wide one under the row), the Jelbie(s) standing on it (transparent 3D, no room), the arrows and the "Drag to Spin" pill, or on the pick page the
    /// tap bands with their name chips.
    /// How far the tallest head pieces stand above the feet on the species page, in canvas units (measured on all 27 pages: only Matcha's antennas, 261, reach the colour dots; the next, Teddy's ears, stop 5 units short).
    private static let headRise: [Int: CGFloat] = [2: 261]
    /// The feet's canvas y on the species page (pedestal top centre): 130 (stage block) + 352.
    private static let feetY: CGFloat = 482
    /// Species page, portrait canvas: the scale of the Jelmiko about his feet that keeps his antennas (balls and stalks) 12 units under the colour dots; 1 for every other species.
    private var headFit: CGFloat {
        guard step == .species, let rise = Self.headRise[info.character] else { return 1 }
        let rows = dotsScroll ? 1 : Self.dotRows(dotPages.count).count
        let dotsBottom = Self.headerTop + Self.dotsCenterY(rows: rows, tabs: tabsOn) + CGFloat(max(rows, 1)) * Self.dotCell / 2
        return min(1, max(0.6, (Self.feetY - (dotsBottom + 12)) / rise))
    }
    /// The header block's top on the portrait canvas.
    private static let headerTop: CGFloat = 70
    private func stageBlock(_ u: CGFloat, chips: Bool = true, fit: CGFloat = 1, tight: Bool = false, bottomRowHidden: Bool = false) -> some View {
        let row = step == .pick
        let proj = rowProjection
        let sharp: CGFloat = HUDLayout.isPad ? max(1, u) : 1          // iPad: the 3D view is made `u` times bigger and drawn back at 1/u, so a bigger stage has real pixels (not a stretched small picture); phone: 1
        return ZStack(alignment: .topLeading) {
            if row {
                rowBackdrop(proj)
            } else {
                PickerPedestal(look: look).pickerKeepClear().offset(x: PickerPedestal.stageCentreX - PickerPedestal.width / 2, y: PickerPedestal.stageTop).offset(x: slideX * 0.15).opacity(slideO)
            }
            Group {
                if showPlaceholder {
                    if row {
                        ForEach(0..<3, id: \.self) { slot in
                            let p = proj[slot]
                            StagePlaceholder(color: look.dot, calm: reduce)
                                .frame(width: 120, height: 128).scaleEffect(max(0.5, CGFloat(p.bodyW) * 420 / 140), anchor: .bottom)
                                .offset(x: dx(p.foot.x) - 60, y: dy(p.foot.y) - 128 + 2)
                        }
                        .transition(.opacity)
                        .allowsHitTesting(false).accessibilityHidden(true)
                    } else {
                        StagePlaceholder(color: look.dot, calm: reduce)
                            .frame(width: 120, height: 128).offset(x: 160, y: 350 - 128)       // stands on the pedestal's top (centre at local y 352)
                            .offset(x: slideX * 0.15).opacity(slideO)
                            .transition(.opacity)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.3), value: showPlaceholder)
            ShowcaseStage(roster: stageRoster, focusFirst: true, fullScreen: false, cutout: true, onReady: { [gen = pageGen] m in stageReady(m, gen: gen) }, silent: row, plantedWave: Self.springPlantedWave, holdGreeting: PickerWarm.shared.holding)
                .id(stageID).frame(width: 420 * sharp, height: 420 * sharp).scaleEffect(1 / sharp, anchor: .topLeading).frame(width: 420, height: 420, alignment: .topLeading)
                .scaleEffect(fit, anchor: UnitPoint(x: 0.5, y: (352 - 46) / 420))          // (feet stay on the pedestal; 1 unless antennas would reach the dots)
                .offset(x: 10, y: 46)
                .opacity(ready ? slideO : 0).offset(x: slideX)
                .animation(.easeInOut(duration: 0.3), value: ready)
                .allowsHitTesting(false)
            if step == .species, let sm = stageModel {          // the bears' roar bubble over the pedestal Jelmiko (the same frame as the stage, so the projection matches)
                RoarBubbleView(care: sm.care, ids: [0], beside: true).frame(width: 420, height: 420).offset(x: 10, y: 46).offset(x: slideX).allowsHitTesting(false)
                SigSparkleView(care: sm.care, ids: [0]).frame(width: 420, height: 420).offset(x: 10, y: 46).offset(x: slideX).allowsHitTesting(false)          // the species signature moves' sparkles (same frame)
            }
            if !row { Color.clear.frame(width: 260, height: 300).pickerKeepClear().offset(x: 90, y: 130).allowsHitTesting(false) }          // the Jelmiko himself: bubbles keep off him too
            if step == .species {
                Rectangle().fill(Color.clear).contentShape(Rectangle()).frame(width: 330, height: 260).pickerKeepClear()
                    .gesture(orbit.simultaneously(with: pinch)).offset(x: 55, y: 215)
                roundButton("chevron.left", label: "Previous Jelmiko", u: u) { step(-1) }.offset(x: tight ? 22 : 14, y: 399 - 130 - 22)
                roundButton("chevron.right", label: "Next Jelmiko", u: u) { step(1) }.offset(x: tight ? 374 : 382, y: 399 - 130 - 22)
                if !bottomRowHidden {          // a phone on its side while the adoption line shows: that row is the line's place
                    dragPill.pickerKeepClear().offset(x: 220 - 60, y: 571 - 130 - 15)
                }
            } else if row {
                rowBands(proj, u: u, chips: chips)
            }
        }
        .frame(width: 440, height: 470, alignment: .topLeading)
    }

    /// One wide pedestal under the row, and (once a pick is made) the spotlight and the ring around the picked Jelbie's feet.
    @ViewBuilder private func rowBackdrop(_ proj: [GameCamera.RowProjection]) -> some View {
        let n = Float(max(proj.count, 1))
        let xc = dx(proj.map(\.foot.x).reduce(0, +) / n)
        let yf = dy(proj.map(\.foot.y).reduce(0, +) / n) + 2
        let ped = PickerPedestal(look: look, width: 420)
        ped.pickerKeepClear().offset(x: xc - 210, y: yf - ped.topH / 2).offset(x: slideX * 0.15).opacity(slideO)
        if let i = picked {
            let p = proj[PickerRow.slot(ofCandidate: i)]
            let bw = CGFloat(p.bodyW) * 420
            Circle().fill(RadialGradient(colors: [Color.white.opacity(0.7), Color.white.opacity(0)], center: .center, startRadius: 0, endRadius: bw * 1.05))
                .frame(width: bw * 2.1, height: bw * 2.1)
                .offset(x: dx(p.mid.x) - bw * 1.05, y: dy(p.mid.y) - bw * 1.05)
                .allowsHitTesting(false).accessibilityHidden(true)
            Ellipse().strokeBorder(Color.white, lineWidth: 3)
                .shadow(color: look.glow.opacity(0.5), radius: 6)
                .frame(width: bw * 1.05, height: bw * 1.05 * 0.28)
                .offset(x: dx(p.foot.x) - bw * 1.05 / 2, y: dy(p.foot.y) - bw * 1.05 * 0.14)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// The three tap targets (vertical bands from the middle between neighbours, from a little above the body down to the chip) with the personality chips under the feet.
    private func rowBands(_ proj: [GameCamera.RowProjection], u: CGFloat, chips: Bool) -> some View {
        let xs = (0..<3).map { dx(proj[PickerRow.slot(ofCandidate: $0)].foot.x) }
        return ZStack(alignment: .topLeading) {
            ForEach(0..<min(3, candidates.count), id: \.self) { i in
                let p = proj[PickerRow.slot(ofCandidate: i)]
                let x0: CGFloat = i == 0 ? 10 : (xs[i - 1] + xs[i]) / 2
                let x1: CGFloat = i == 2 ? 430 : (xs[i] + xs[i + 1]) / 2
                let y0 = dy(p.top.y - 0.03)
                let chipTop = dy(p.foot.y) + 14
                let chipH = min(hitMin(u), max(26, 420 - chipTop))
                let gap = min(i > 0 ? xs[i] - xs[i - 1] : .infinity, i < 2 ? xs[i + 1] - xs[i] : .infinity)
                let chipW = min(90, gap * 0.9)
                let sel = picked == i
                let pers = candidates[i].traits.personality
                Button { pickCandidate(i) } label: {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        if chips {
                            HStack(spacing: 5) {
                                Image(systemName: pers.symbol).font(.system(size: 14, weight: .black))
                                Text(pers.title).font(SK.font(14, .black)).lineLimit(1).minimumScaleFactor(0.55)
                            }
                            .foregroundStyle(sel ? SK.cream : SK.ink)
                            .padding(.horizontal, 10).frame(width: chipW, height: chipH)
                            .background(Capsule().fill(sel ? SK.ink : Color.white.opacity(0.7)))
                            .pickerKeepClear()
                            .scaleEffect(sel ? 1 : (tapped || reduce ? 1 : (breathe ? 1.05 : 1)))
                            .animation(tapped || reduce ? nil : .easeInOut(duration: 1.6).repeatForever(autoreverses: true).delay(Double(i) * 0.25), value: breathe)
                            .offset(x: xs[i] - x0 - chipW / 2, y: chipTop - y0)
                        }
                    }
                    .frame(width: x1 - x0, height: chipTop + chipH - y0, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pickerKeepClear()
                .offset(x: x0, y: y0)
                .accessibilityLabel("\(pers.title), option \(i + 1) of 3").accessibilityHint("Opens their details")
                .accessibilityAddTraits(sel ? .isSelected : [])
                .accessibilityHidden(!chips)
                .accessibilityIdentifier("adopt-cand-\(i)")
            }
        }
    }

    private var orbit: some Gesture {
        DragGesture(minimumDistance: 3).onChanged { v in
            let dx = v.translation.width - lastDrag.width, dy = v.translation.height - lastDrag.height
            lastDrag = v.translation
            camera.drag(dx: Float(dx), dy: Float(dy))
        }.onEnded { _ in lastDrag = .zero; camera.endDrag() }
    }
    private var pinch: some Gesture {
        MagnifyGesture().onChanged { v in
            if !pinching { pinching = true; camera.beginZoom() }
            camera.zoom(magnification: Float(v.magnification))
        }.onEnded { _ in pinching = false }
    }

    private var dragPill: some View {
        HStack(spacing: 7) {
            Image(systemName: "arrow.counterclockwise").font(.system(size: 13, weight: .heavy))
            Text("Drag to Spin").font(SK.font(15, .heavy))
        }
        .foregroundStyle(SK.ink).frame(width: 120, height: 30)
        .background(Capsule().fill(Color.white.opacity(0.58)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
        .accessibilityHidden(true)
    }

    // MARK: card (design box 408 x 252)

    private func sheetCard(_ u: CGFloat, height: CGFloat = 252, width cw: CGFloat = 408) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(look.card).shadow(color: look.glow.opacity(0.22), radius: 6, y: 3)
            Capsule().fill(SK.ink.opacity(0.16)).frame(width: 22, height: 5).offset(x: (cw - 22) / 2, y: 8).accessibilityHidden(true)
            if naming { nameCard(u) } else if step == .pick { pickCard(u, height: height, width: cw) } else {
                tabs(u, width: cw - 28).offset(x: 14, y: 23)
                Group {
                    switch tab {
                    case .about: aboutTab(u, width: cw)
                    case .moves: movesTab(u, width: cw)
                    }
                }
                .frame(width: cw, height: 252, alignment: .topLeading)
                .id("\(page)-\(tab.rawValue)").transition(.opacity)
            }
        }
        .frame(width: cw, height: height)
        .pickerKeepClear()
    }

    private func tabs(_ u: CGFloat, width: CGFloat = 380) -> some View {
        HStack(spacing: 0) {
            ForEach(PickerTab.allCases, id: \.rawValue) { t in
                Button { AudioHub.shared.uiTap(); withAnimation(.easeOut(duration: 0.18)) { tab = t } } label: {
                    Text(t.title).font(SK.font(16, tab == t ? .heavy : .bold)).foregroundStyle(tab == t ? SK.ink : SK.ink.opacity(0.8))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(Capsule().fill(tab == t ? look.tabFill : Color.clear))
                        .overlay(Capsule().strokeBorder(tab == t ? look.tabLine : Color.clear, lineWidth: 1.5))
                        .frame(minHeight: hitMin(u))        // a 44 pt touch target around the 34 pt pill
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(tab == t ? .isSelected : []).accessibilityIdentifier("picker-tab-\(t.title.lowercased())")
            }
        }
        .padding(3).frame(width: width, height: 40)
        .background(Capsule().fill(SK.ink.opacity(0.06)))
    }

    private func aboutTab(_ u: CGFloat, width cw: CGFloat = 408) -> some View {
        let wide = cw > 408          // (the iPad's wide card: the text takes the width, the three tiles share it; the phone's numbers are kept as they were)
        let tw: CGFloat = wide ? (cw - 56) / 3 : 117
        let xs: [CGFloat] = wide ? [14, 14 + tw + 14, 14 + 2 * (tw + 14)] : [14, 145, 277]
        return ZStack(alignment: .topLeading) {
            // the text takes the first size that fits its 64-high box (16 pt, then 15, then 14 pt), so even a 3-line About never reaches the tiles below it
            ViewThatFits(in: .vertical) {
                aboutText(16, spacing: 4, width: cw - 63)
                aboutText(15, spacing: 3, width: cw - 63)
                aboutText(14, spacing: 2, width: cw - 63)
            }
            .frame(width: cw - 63, height: 64, alignment: wide ? .leading : .topLeading).offset(x: 22, y: 76)
            if wide {          // (the wide card: the tiles are as tall as their content, 70 units for one-line values, and all three the same height)
                HStack(alignment: .top, spacing: 14) {
                    tile("Best at", dot: SpeciesInfo.jarNames.firstIndex(of: info.bestAt).map { Self.jarColor($0) }, value: info.bestAt, u: u, width: tw, fit: true)
                    tile("Signature", dot: nil, value: info.signature, u: u, width: tw, fit: true)
                    tile("Loves", dot: nil, value: info.loves, u: u, width: tw, fit: true)
                }.fixedSize(horizontal: false, vertical: true).offset(x: 14, y: 150)
            } else {
                tile("Best at", dot: SpeciesInfo.jarNames.firstIndex(of: info.bestAt).map { Self.jarColor($0) }, value: info.bestAt, u: u, width: tw).offset(x: xs[0], y: 150)
                tile("Signature", dot: nil, value: info.signature, u: u, width: tw).offset(x: xs[1], y: 150)
                tile("Loves", dot: nil, value: info.loves, u: u, width: tw).offset(x: xs[2], y: 150)
            }
        }
    }

    private func aboutText(_ size: CGFloat, spacing: CGFloat, width: CGFloat = 345) -> some View {
        Text(info.about).font(SK.font(size, .medium)).foregroundStyle(SK.ink).lineSpacing(spacing).fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .topLeading)
    }

    /// One fact tile: the label on one shared baseline (top-aligned), the value at one size that wraps to two lines instead of shrinking; the three tiles are the same height.
    private func tile(_ title: String, dot: Color?, value: String, u: CGFloat = 1, width: CGFloat = 117, fit: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(SK.font(fs(12.5, real: 11.5, u), .bold)).foregroundStyle(Self.labelInk).lineLimit(1)
            HStack(alignment: .top, spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 13, height: 13).padding(.top, 4) }          // (centred on the first line of the value)
                Text(value).font(SK.font(17, .black)).foregroundStyle(SK.ink).lineSpacing(2).lineLimit(HUDLayout.isPad && !fit ? 1 : 2).minimumScaleFactor(HUDLayout.isPad && !fit ? 0.7 : 1)          // (iPad sideways card: "Blue flash" stays on one line)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 13).padding(.top, 10).padding(.bottom, 8)
        .frame(width: width, height: fit ? nil : 90, alignment: .topLeading)
        .frame(minHeight: fit ? 70 : nil, maxHeight: fit ? .infinity : nil, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(SK.ink.opacity(0.055)))
        .accessibilityElement(children: .combine)
    }


    static func jarColor(_ i: Int) -> Color { [SK.pink, SK.honeyDeep, SK.sky, Color(hex: 0xB58BDB), SK.mint][i % 5] }

    private func movesTab(_ u: CGFloat, width cw: CGFloat = 408) -> some View {
        let rowW = cw - 28          // (380 on the phone)
        let f: CGFloat = cw > 408 && info.moves.count == 1 ? 1.5 : 1          // (the wide iPad card with a single move: the row is 1.5x and stands in the middle of the card, not at the top of an empty one; phone / sideways: 1)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(info.moves.enumerated()), id: \.element.id) { k, m in
                let cy: CGFloat = f > 1 ? 158 : [103, 160, 212][k], h: CGFloat = (k == 0 ? 56 : 52) * f, on = k == selectedMove
                Button { playTapped(k, m) } label: {
                    ZStack(alignment: .topLeading) {
                        if on { RoundedRectangle(cornerRadius: 17, style: .continuous).fill(look.rowHi).frame(width: rowW, height: h) }
                        Circle().fill(on ? Color.white : SK.ink.opacity(0.07)).frame(width: 38 * f, height: 38 * f).offset(x: 14, y: (h - 38 * f) / 2)
                        Image(systemName: m.icon).font(.system(size: 16 * f, weight: .bold)).foregroundStyle(SK.ink).frame(width: 38 * f, height: 38 * f).offset(x: 14, y: (h - 38 * f) / 2)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.title).font(SK.font(19 * f, .black)).foregroundStyle(SK.ink)
                            Text(m.subtitle).font(SK.font(fs(15, real: 11.5, u) * f, .semibold)).foregroundStyle(SK.ink.opacity(0.8))
                        }
                        .offset(x: 61 * f, y: (h - 40 * f) / 2)
                        Image(systemName: "play.fill").font(.system(size: 13 * f, weight: .black)).foregroundStyle(SK.cream)
                            .frame(width: 36 * f, height: 36 * f).background(Circle().fill(SK.ink))
                            .offset(x: f > 1 ? rowW - 50 * f : cw - 78, y: (h - 36 * f) / 2)
                    }
                    .frame(width: rowW, height: h, alignment: .topLeading)
                    .contentShape(Rectangle())          // the whole row is the button, not just the play disc
                }
                .buttonStyle(.plain).accessibilityLabel("Play \(m.title)").accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("picker-move-\(k)")
                .offset(x: 14, y: cy - h / 2)
            }
        }
    }

    /// A tap on a trick row: the highlight moves to it and the Jelmiko on the pedestal does it at once (a second tap replays it).
    private func playTapped(_ k: Int, _ m: SpeciesMoveInfo) {
        AudioHub.shared.uiTap()
        selectedMove = k
        playMove(m.move)
    }

    /// Runs `move` on the pedestal Jelmiko now: cuts in on the hello wave, an idle or a hop (never dropped); ends back on the mark facing the camera.
    private func playMove(_ move: StageMove) {
        guard let m = stageModel, !m.paused, let b = m.care.brainFor(0) else { return }
        guard let r = PreviewMove.route(move, feature: b.feature, wingsFolded: b.wingsFolded) else { return }
        b.previewMoveReq = r
        refaceSoon(m)
    }

    // MARK: the pick page's card (design box 408 x 252)

    /// The food's name, symbol and tint (a store food id).
    private func snackInfo(_ id: String) -> (name: String, symbol: String, tint: Color) {
        guard let c = Consumables.with(id: id) else { return (id.capitalized, "fork.knife", SK.honeyDeep) }
        func srgb(_ v: Float) -> Double { Double(v <= 0.0031308 ? 12.92 * v : 1.055 * powf(v, 1 / 2.4) - 0.055) }
        let p = c.palette.primary
        return (c.name, c.symbol, Color(red: srgb(p.x), green: srgb(p.y), blue: srgb(p.z)))
    }
    /// "Classic", "Soft", "Deep" or the rare colour; its label and swatch.
    private func shadeInfo(_ c: JellyCandidate) -> (label: String, value: String, dot: Color) {
        guard let v = c.variant else { return ("Shade", "Classic", look.dot) }
        let s = v.swatch
        let dot = Color(red: Double(s.x), green: Double(s.y), blue: Double(s.z))
        return (v.title == "Soft" || v.title == "Deep" ? "Shade" : "Rare Colour", v.displayTitle, dot)
    }

    private func rareTag(id: String = "adopt-rare-tag") -> some View {
        Text("Rare").font(SK.font(12.5, .black)).foregroundStyle(SK.ink)
            .padding(.horizontal, 10).frame(height: 22)
            .background(Capsule().fill(Color(hex: 0xFFD65C)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
            .accessibilityIdentifier(id)
    }

    /// One fact tile of the pick card: the small label ABOVE the value, both allowed a second line (a long snack name or a larger text size never overlaps or clips). Two share a row.
    private func pickTile(_ title: String, symbol: String?, tint: Color, dot: Color?, value: String, u: CGFloat = 1) -> some View {
        HStack(alignment: .center, spacing: 8) {
            if let symbol { Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(tint).frame(width: 22) }
            if let dot { Circle().fill(dot).frame(width: 18, height: 18).overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(SK.font(fs(12, real: 11.5, u), .bold)).foregroundStyle(Self.labelInk).lineLimit(2).minimumScaleFactor(0.9).fixedSize(horizontal: false, vertical: true)
                Text(value).font(SK.font(fs(15.5, real: 11, u), .black)).foregroundStyle(SK.ink).lineLimit(2).minimumScaleFactor(0.9).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(SK.ink.opacity(0.055)))
        .accessibilityElement(children: .combine)
    }

    /// The colour chip of a personality's Jelly Show style (the Show's own tag colour).
    private func showStyleColor(_ p: JellyPersonality) -> Color { WearTag(rawValue: p.showStyle.lowercased()).map { ShowUI.tag($0) } ?? SK.ink }

    /// The card's tile with the chip on top, then the small label, then the value (three share a row: each value may take two lines, never truncated).
    private func stackTile(_ title: String, symbol: String?, tint: Color, dot: Color?, value: String, u: CGFloat = 1) -> some View {
        let small = u < 0.9          // a small phone: tighter padding, a smaller chip, the label may shrink
        let chip: AnyView = symbol.map { AnyView(Image(systemName: $0).font(.system(size: small ? 17 : 19, weight: .bold)).foregroundStyle(tint).frame(height: 20, alignment: .leading)) }
            ?? dot.map { AnyView(Circle().fill($0).frame(width: small ? 16 : 20, height: small ? 16 : 20).overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)).frame(height: 20, alignment: .leading)) }
            ?? AnyView(EmptyView())
        let label = Text(title).font(SK.font(fs(12, real: 11.5, u), .bold)).foregroundStyle(Self.labelInk)
        return VStack(alignment: .leading, spacing: 2) {
            chip          // (a small phone too: the chip on its own line, the label one line under it, shrunk to fit, so the two never touch)
            label.lineLimit(1).minimumScaleFactor(small ? 0.7 : 0.92)
            Text(value).font(SK.font(16, .black)).foregroundStyle(SK.ink).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, small ? 6 : 10).padding(.vertical, small ? 6 : 9)
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 96, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(SK.ink.opacity(0.055)))
        .accessibilityElement(children: .combine)
    }

    private func pickCard(_ u: CGFloat, height: CGFloat, width cw: CGFloat = 408) -> some View {
        Group {
            if let c = pickedCand {
                let t = c.traits, p = t.personality, snack = snackInfo(t.snack), shade = shadeInfo(c)
                let row = height < 160          // the iPad's sideways pick card: title + blurb on the left, the four tiles in one row on the right
                ZStack(alignment: .topLeading) {
                    Circle().fill(look.rowHi).frame(width: 40, height: 40)
                        .overlay(Image(systemName: p.symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(SK.ink)).offset(x: 16, y: 16)
                    Text(p.title).font(SK.font(26, .black)).foregroundStyle(SK.ink).lineLimit(1).frame(height: 40, alignment: .leading).offset(x: 66, y: 16)
                    if c.variant?.rare == true { rareTag().offset(x: row ? 150 : cw - 16 - 56, y: row ? 70 : 25) }
                    Text(p.blurb).font(SK.font(15, .medium)).foregroundStyle(SK.ink.opacity(0.75)).lineLimit(1).offset(x: 18, y: 60)
                    if row {
                        HStack(alignment: .top, spacing: 8) {
                            stackTile("Favourite Snack", symbol: snack.symbol, tint: snack.tint, dot: nil, value: snack.name, u: u)
                            stackTile(shade.label, symbol: nil, tint: SK.ink, dot: shade.dot, value: shade.value, u: u)
                            stackTile("Jelly Show Style", symbol: nil, tint: SK.ink, dot: showStyleColor(p), value: p.showStyle, u: u)
                            stackTile("Signature", symbol: info.signatureIcon, tint: SK.ink, dot: nil, value: info.signature, u: u)
                        }
                        .frame(width: cw - 244, height: height - 24).offset(x: 230, y: 12)
                    } else {
                    HStack(alignment: .top, spacing: 8) {
                        stackTile("Favourite Snack", symbol: snack.symbol, tint: snack.tint, dot: nil, value: snack.name, u: u)
                        stackTile(shade.label, symbol: nil, tint: SK.ink, dot: shade.dot, value: shade.value, u: u)
                        stackTile("Jelly Show Style", symbol: nil, tint: SK.ink, dot: showStyleColor(p), value: p.showStyle, u: u)
                    }
                    .frame(width: cw - 28, height: 96).offset(x: 14, y: 94)
                    if height > Self.pickCardH + 20 {          // the portrait card: a second row of the species' own facts
                        pickTile("Signature", symbol: info.signatureIcon, tint: SK.ink, dot: nil, value: info.signature, u: u)
                            .frame(width: cw - 28, height: 60).offset(x: 14, y: 198)
                    }
                    }
                }
                .frame(width: cw, height: height, alignment: .topLeading)
                .id("pick-\(picked ?? -1)").transition(.opacity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(p.title). \(p.blurb) Favourite snack \(snack.name). \(shade.label) \(shade.value). Jelly Show style \(p.showStyle).")
            } else {
                Text("Tap a Jelmiko to meet them").font(SK.font(19, .black)).foregroundStyle(SK.ink).frame(width: cw, height: height)
            }
        }
        .animation(.easeOut(duration: 0.18), value: picked)
    }

    /// The pick page in the large-text column: the card's content stacked.
    private var flowPick: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let c = pickedCand {
                let t = c.traits, p = t.personality, snack = snackInfo(t.snack), shade = shadeInfo(c)
                HStack(spacing: 10) {
                    Circle().fill(look.rowHi).frame(width: 40, height: 40).overlay(Image(systemName: p.symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(SK.ink))
                    Text(p.title).font(SK.font(26, .black)).foregroundStyle(SK.ink)
                    Spacer(minLength: 4)
                    if c.variant?.rare == true { rareTag() }
                }
                Text(p.blurb).font(SK.font(16, .medium)).foregroundStyle(SK.ink.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
                let layout = dts.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                layout {
                    pickTile("Favourite Snack", symbol: snack.symbol, tint: snack.tint, dot: nil, value: snack.name)
                    pickTile(shade.label, symbol: nil, tint: SK.ink, dot: shade.dot, value: shade.value)
                    pickTile("Jelly Show Style", symbol: nil, tint: SK.ink, dot: showStyleColor(p), value: p.showStyle)
                }
            }
        }
    }

    /// Large text: the three choices as real buttons under the stage (the in-stage chips are too small to keep at 44 pt there).
    private var candidateRow: some View {
        let layout = dts.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            ForEach(0..<candidates.count, id: \.self) { i in
                let p = candidates[i].traits.personality, sel = picked == i
                Button { pickCandidate(i) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: p.symbol)
                        Text(p.title).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .font(SK.font(17, .black)).foregroundStyle(sel ? SK.cream : SK.ink)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(sel ? SK.ink : Color.white.opacity(0.7)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(p.title), option \(i + 1) of 3").accessibilityHint("Opens their details")
                .accessibilityAddTraits(sel ? .isSelected : []).accessibilityIdentifier("adopt-cand-\(i)")
            }
        }
    }

    // MARK: button and naming

    /// The name field: dark text on the white pill whatever the system appearance, a visible placeholder, 44 pt tall at least.
    private func nameField(_ u: CGFloat) -> some View {
        TextField("", text: $name, prompt: Text(suggested).foregroundStyle(SK.ink.opacity(0.4)))
            .focused($nameFocused)
            .textInputAutocapitalization(.words).autocorrectionDisabled().submitLabel(.done)
            .font(SK.font(26, .heavy)).foregroundStyle(SK.ink).tint(SK.ink).multilineTextAlignment(.center)
            .padding(.horizontal, 14).frame(minHeight: max(56, hitMin(u)))
            .background(Capsule().fill(Color.white.opacity(0.9)))
            .overlay(Capsule().strokeBorder(look.tabLine, lineWidth: 3))
            .onChange(of: name) { _, v in if v.count > JellyRoster.nameLimit { name = String(v.prefix(JellyRoster.nameLimit)) } }
            .onSubmit { bringHome() }
            .accessibilityIdentifier("adopt-name")
    }

    private func nameCard(_ u: CGFloat) -> some View {
        VStack(spacing: 14) {
            Text(namingPrompt).font(SK.font(19, .black)).foregroundStyle(SK.ink).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
            nameField(u)
            ideasRow(u)
        }
        .padding(.horizontal, 20).padding(.top, kbUp ? 22 : 26).frame(width: 408, alignment: .top)
    }

    /// Three name ideas for the chosen Jelbie (the first is the name he gets when the field is left empty); a tap fills the name field.
    private var nameIdeas: [String] { NameIdeas.ideas(species: pick, index: picked ?? 1, taken: taken) }

    private func ideasRow(_ u: CGFloat) -> some View {
        let h = min(max(36, hitMin(u)), 52)
        let layout = dts.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 7))
        return layout {
            Text("Ideas:").font(SK.font(14, .bold)).foregroundStyle(SK.ink.opacity(0.62)).fixedSize().accessibilityHidden(true)
            ForEach(Array(nameIdeas.enumerated()), id: \.offset) { k, idea in
                let on = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == idea.lowercased()
                Button { AudioHub.shared.uiTap(); name = idea } label: {
                    Text(idea).font(SK.font(16, .heavy)).foregroundStyle(on ? SK.cream : SK.ink).lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34)
                        .background(Capsule().fill(on ? SK.ink : Color.white.opacity(0.78)))
                        .overlay(Capsule().strokeBorder(look.tabLine.opacity(on ? 0 : 0.9), lineWidth: 1.5))
                        .frame(height: h).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Name idea: \(idea)").accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("adopt-idea-\(k)")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var finalName: String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return suggested }
        return JellyRoster.uniqueName(t, taken: taken)          // a typed name equal to one at home becomes "Rex 2"
    }

    @State private var fullTap = false
    private var ctaID: String { step == .species ? "adopt-meet" : "adopt-pick" }
    /// The species page always opens the pick page (browsing is never blocked); the price is checked per candidate there.
    private var ctaEnabled: Bool { step == .pick ? canAdopt : true }
    /// The locked Spring's one button: "Unlock Full Game · <App Store price>". It opens the Full Game page, which holds the real-money line, the press-and-hold check and the buy.
    private var unlockText: String { FullGameCTA.label(price: store.fullGamePrice, pending: store.isFullGamePending) }
    private var unlockAct: FullGameCTA { FullGameCTA.action(hasPrice: store.fullGamePrice != nil, pending: store.isFullGamePending, busy: store.isFullGameBusy) }
    private var unlockEnabled: Bool { unlockAct != .wait }
    private func unlockLabel(_ u: CGFloat) -> some View {
        Text(unlockText)          // (no "Costs Real Money" line here: the Full Game page says it; the price is on the button)
            .accessibilityLabel(store.fullGamePrice.map { "Unlock Full Game, \($0)." } ?? (store.isFullGamePending ? unlockText : FullGameCTA.accessibilityNoPrice))
    }
    /// The locked button opens the Full Game page (price or not: the page buys, or asks the App Store again). Only a pending approval holds it.
    private func unlockTapped() { if unlockAct != .wait { fullGameRequest = true } }
    private func ctaAction() {
        guard !locked else { return }
        switch step {
        case .species: toPick()
        case .pick: toNaming()
        case .naming: bringHome()
        }
    }

    /// Home AND Camp are full on the species page (re-read from the live lists every redraw: when the page appears and after a bring-home lands): every adopt button greys and says so when tapped (SpringDelivery.noRoomText).
    private var roomFull: Bool { mode != .first && step == .species && !locked && SpringStates.bothFull(home: home.count, camp: camp.count) }
    private func fullButton(_ u: CGFloat, width: CGFloat, big: Bool) -> some View {
        let h: CGFloat = big ? 70 : 63
        return VStack(spacing: 8) {
            if fullTap { Text(SpringDelivery.noRoomText).font(SK.font(15, .bold)).foregroundStyle(SK.ink).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(width: width).accessibilityIdentifier("adopt-full-message") }
            Button { AudioHub.shared.uiTap(); fullTap = true; A11yAnnounce.say(SpringDelivery.noRoomText) } label: {
                speciesLabel(u).font(SK.font(big ? 24 : 21, .black)).foregroundStyle(SK.ink.opacity(0.7)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                    .padding(.horizontal, 16).frame(width: width, height: h).background(Capsule().fill(Color(hex: 0xD9D4CC)))
            }
            .buttonStyle(.plain).accessibilityIdentifier(ctaID).accessibilityLabel("\(info.name). \(SpringDelivery.noRoomText)").accessibilityHint(SpringDelivery.noRoomText)
        }
        .onChange(of: page) { _, _ in fullTap = false }
    }

    private func cta(_ u: CGFloat, width: CGFloat = 400, big: Bool = false) -> some View {
        Group {
            if roomFull { fullButton(u, width: width, big: big) }
            else if naming { ctaButton(Text(namingText), enabled: true, id: "adopt-bring-home", width: width, big: big) { bringHome() } }
            else if locked { ctaButton(unlockLabel(u), enabled: unlockEnabled, id: "adopt-unlock", width: width, big: big) { unlockTapped() } }
            else { ctaButton(ctaLabel(u), enabled: ctaEnabled, id: ctaID, width: width, big: big) { ctaAction() } }
        }
        .pickerKeepClear()
    }

    @ViewBuilder private func ctaLabel(_ u: CGFloat) -> some View {
        switch step {
        case .species: speciesLabel(u)
        case .naming: Text(namingText)
        case .pick:
            switch pickState {
            case .price(let p):
                if owns { HStack(spacing: 8) { Image(systemName: "checkmark.seal.fill"); Text("Yours \u{00B7} Adopt free") } }
                else { HStack(spacing: 8) { Text(SpringStates.pickText(.free, title: pickedTitle)); JellyCoinIcon(size: 28); Text(p.coinText) } }
            default: Text(SpringStates.pickText(pickState, title: pickedTitle))
            }
        }
    }
    /// The species page's button: "<name> · coin price" with one small line under it when it matters (need more / Goes to Camp / Home and Camp are full / or $2.99).
    private var speciesButton: SpringStates.SpeciesButton {
        let coins = mode == .first ? 0 : AdoptionPrice.next(home: home.count, camp: camp.count, rare: false, special: info.isSpecial, species: info.character)
        return SpringStates.speciesButton(first: mode == .first, owned: owns, coins: coins, wallet: wallet.count, home: home.count, camp: camp.count, money: nil)
    }
    @ViewBuilder private func speciesLabel(_ u: CGFloat) -> some View {
        let b = speciesButton
        if mode == .first { Text("Take Home").accessibilityLabel("Take Home") }          // the welcome gift: one pick, the same words on every page (no name, no "Free")
        else { speciesLabelFull(u, b) }
    }
    @ViewBuilder private func speciesLabelFull(_ u: CGFloat, _ b: SpringStates.SpeciesButton) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 8) {
                Text(info.name)
                switch b.price {
                case .free: Text("\u{00B7} Free")
                case .yours: Text("\u{00B7} Yours \u{00B7} Free")
                case .coins(let p): Text("\u{00B7}"); JellyCoinIcon(size: 26); Text(p.coinText).opacity(b.dim ? 0.55 : 1)
                case nil: EmptyView()
                }
            }
            if let n = b.note { Text(n).font(SK.font(fs(12.5, real: 11.5, u), .bold)).opacity(0.9) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(speciesButtonA11y(b))
    }
    private func speciesButtonA11y(_ b: SpringStates.SpeciesButton) -> String {
        var t = info.name
        switch b.price { case .free: t += ", free"; case .yours: t += ", yours, free"; case .coins(let p): t += ", \(p.coinText) JellyCoins"; case nil: break }
        if let n = b.note { t += ". \(n)" }
        return t
    }
    /// The picked Jelmiko's personality title ("Cuddly"), for the button.
    private var pickedTitle: String? { pickedCand?.traits.personality.title }
    /// The pick page's button state (SpringStates has the table).
    private var pickState: SpringStates.Pick {
        SpringStates.pick(first: mode == .first, hasPick: pickedCand != nil, home: home.count, camp: camp.count, wallet: wallet.count, price: price)
    }
    /// "Bring <name> home", or "Send <name> to Camp" when home is full.
    private var namingText: String { mode == .first ? "Bring \(finalName) Home" : SpringStates.namingText(name: finalName, home: home.count, camp: camp.count) }

    /// The big dark-brown pill with a darker bottom lip.
    private func ctaButton<T: View>(_ title: T, enabled: Bool, id: String, width: CGFloat = 400, big: Bool = false, _ action: @escaping () -> Void) -> some View {
        let h: CGFloat = big ? 70 : 63          // (the iPad's wide page: a taller, larger-type button)
        return Button { AudioHub.shared.uiTap(); action() } label: {
            ZStack(alignment: .top) {
                Capsule().fill(Color(hex: 0x2E1E12)).frame(height: h).offset(y: 5)
                Capsule().fill(SK.ink).frame(height: h)
                title.font(SK.font(big ? 24 : 21, .black)).foregroundStyle(SK.cream).multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 16).frame(height: h)
            }
            .frame(width: width, height: h + 5, alignment: .top)
            .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain).disabled(!enabled).accessibilityIdentifier(id)
    }

    // MARK: paging

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { v in
            guard step == .species, !coverUp, abs(v.translation.width) > abs(v.translation.height) else { return }
            step(v.translation.width < 0 ? 1 : -1)
        }
    }

    private func step(_ d: Int) {
        guard step == .species else { return }
        let dp = dotPages          // arrows and swipe stay inside the current tab (wrapping at its ends); the Welcome pick's list is every page, as before
        guard dp.count > 1 else { return }
        let at = dp.firstIndex(of: page) ?? 0
        move(to: dp[(at + d + dp.count) % dp.count], dir: d)
    }

    private func jump(to i: Int) {
        guard step == .species, i != page else { return }
        move(to: i, dir: i > page ? 1 : -1)
    }

    /// Slides the Jelbie out, swaps the species, slides the new one in (a fade only with Reduce Motion).
    private func move(to next: Int, dir: Int) {
        guard !paging else { return }
        paging = true
        camera.reset()
        withAnimation(.easeIn(duration: 0.16)) { slideX = reduce ? 0 : CGFloat(-dir) * 160; slideO = 0 }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 170_000_000)
            ready = false; stageModel = nil; pageGen += 1
            Self.setSinglePreview(species: order[next], variant: nil)
            page = next; selectedMove = 0
            camera.setSpecies(order[next])
            slideX = reduce ? 0 : CGFloat(dir) * 160
            withAnimation(reduce ? .easeOut(duration: 0.25) : .spring(response: 0.42, dampingFraction: 0.8)) { slideX = 0; slideO = 1 }
            paging = false
        }
    }

    // MARK: steps (species -> pick -> naming)

    private var backSymbol: String { step != .species || mode == .first ? "chevron.left" : "xmark" }
    private var backLabel: String { step != .species ? "Back" : (mode == .first ? "Back to the Menu" : "Close") }
    /// One step back: naming -> pick (the pick is kept) -> species -> the menu / the room.
    private func goBack() {
        switch step {
        case .naming: backToPick()
        case .pick: backToSpecies()
        case .species: cancel()
        }
    }

    /// A step change swaps the stage (the old Jelbie(s) go, the placeholder covers the build); the generation makes a stale stage's ready callback harmless.
    private func resetStage() { ready = false; stageModel = nil; pageGen += 1; emoteTask?.cancel() }

    /// "Pick your <species>": the day's three Jelbies of this species stand side by side.
    private func toPick() {
        guard step == .species, !paging, !locked else { return }
        candidates = Self.makeCandidates(mode: mode, species: pick, dayKey: dayKey, home: home, camp: camp)
        Self.setRowPreviews(candidates)
        picked = 1; tapped = false
        resetStage()
        rowSpots = GameCamera.pickRowSpots(count: JellyRoster.previewSlots); camera.setRow(species: pick); camEpoch += 1
        withAnimation(.easeOut(duration: 0.2)) { step = .pick }
    }

    /// "This one!": the chosen Jelbie alone, big, in its own colour, for the name.
    private func toNaming() {
        guard step == .pick, let c = pickedCand, canAdopt(c) else { return }
        Self.setSinglePreview(species: pick, variant: c.variant)
        resetStage()
        camera.setNaming()
        name = ""
        if DevArgs.enabled, let n = UserDefaults.standard.string(forKey: "AdoptName"), !n.isEmpty { name = String(n.prefix(JellyRoster.nameLimit)) }          // (capture aid: `-AdoptName X` starts the name field with X)
        withAnimation(.easeOut(duration: 0.2)) { step = .naming }
        nameFocused = true
    }

    private func backToPick() {
        guard step == .naming else { return }
        nameFocused = false
        Self.setRowPreviews(candidates)
        resetStage()
        rowSpots = GameCamera.pickRowSpots(count: JellyRoster.previewSlots); camera.setRow(species: pick); camEpoch += 1
        withAnimation(.easeOut(duration: 0.2)) { step = .pick }
    }

    private func backToSpecies() {
        guard step == .pick else { return }
        picked = nil
        Self.setSinglePreview(species: pick, variant: nil)
        resetStage()
        camera.setSpecies(pick); camera.engage()
        withAnimation(.easeOut(duration: 0.2)) { step = .species }
    }

    // MARK: the Jelbie's moves

    private func stageReady(_ m: MelonModel, gen: Int) {
        guard gen == pageGen else { return }          // a stale stage (an old page or step) must never mark the new one ready
        FrameLog.mark("picker-stage-ready"); PickerWarm.shared.ready = true
        stageModel = m
        m.care.previewFaceCamera()
        if step == .pick { ready = true; landedRow(m); return }          // (the row stage waited for its close-up camera itself: `ShowcaseStage`)
        if HUDLayout.isPad {          // iPad: show him only once the close-up camera has settled (else a slow first frame shows him as a speck in the wide room view)
            Task { @MainActor in
                for _ in 0..<80 where m.care.focus.blend < 0.97 { try? await Task.sleep(nanoseconds: 100_000_000) }
                if stageModel === m, gen == pageGen { ready = true; landed(m) }
            }
            return
        }
        ready = true
        landed(m)
    }

    private func landed(_ m: MelonModel) {
        guard PickerWarm.shared.holding else { m.care.brainFor(0)?.playHeldWave(); landedNow(m); return }
        Task { @MainActor in          // built under the opening story: the hello, the hop and the emotes wait until the picker is seen
            await PickerWarm.shared.waitRevealed()
            guard stageModel === m, !m.paused else { return }
            m.care.brainFor(0)?.playHeldWave()
            landedNow(m)
        }
    }

    private func landedNow(_ m: MelonModel) {
        Task { @MainActor in           // landing: a happy hop (or the flutter hop for wings)
            try? await Task.sleep(nanoseconds: 450_000_000)
            await waitForWave(m)          // (the hello wave finishes first: a hop in the middle of it froze the raised arm on the jumping body)
            guard stageModel === m, !m.paused else { return }
            perform(pick == 3 || pick == JellyRoster.pearlID ? .idle(.flapHop) : .hop)
        }
        startEmotes(for: pick)
    }

    /// `-SpringArmOld 1` = the old behaviour (a hop may start while the arrival wave is still playing).
    static var springArmOld: Bool { UserDefaults.standard.bool(forKey: "SpringArmOld") }
    /// `-SpringWaveFoot 1` = the old behaviour (the hello wave lifts the foot on the Jelly Spring too).
    static var springWaveFoot: Bool { UserDefaults.standard.bool(forKey: "SpringWaveFoot") }
    /// What the Jelly Spring's stages are built with: the wave keeps both feet planted (unless `-SpringWaveFoot 1`).
    static var springPlantedWave: Bool { !springWaveFoot }
    /// True while the stage's Jelbie (slot) is in its hello wave: the wave script runs or the keyframed arm is out.
    private func waveBusy(_ m: MelonModel, slot: Int = 0) -> Bool {
        guard let b = m.care.brainFor(slot) else { return false }
        if case .wave = b.script { return true }
        return b.armActive
    }
    /// Waits (at most 8 s: the phone's keyframe precompute defers the wave by about 3 s) until the hello wave is over, so no hop / emote cuts into it. Nothing to wait for with `-SpringArmOld 1`.
    private func waitForWave(_ m: MelonModel) async {
        guard !Self.springArmOld else { return }
        for _ in 0..<160 where waveBusy(m) && !Task.isCancelled && stageModel === m { try? await Task.sleep(nanoseconds: 50_000_000) }
    }

    /// The three say hello left to right, then each shows its personality now and then.
    private func landedRow(_ m: MelonModel) {
        Task { @MainActor in
            for i in 0..<3 {
                try? await Task.sleep(nanoseconds: i == 0 ? 450_000_000 : 200_000_000)
                guard step == .pick, stageModel === m, !m.paused else { return }
                let slot = PickerRow.slot(ofCandidate: i)
                if reduce { m.care.brainFor(slot)?.blinkRequested = true } else { m.care.previewHop(slot) }
            }
        }
        startRowEmotes()
    }

    /// While the player reads, the Jelbie does one gentle, in-place move or expression every few seconds that suits its personality (the naming step: the chosen one's).
    private func startEmotes(for character: Int) {
        emoteTask?.cancel()
        emoteTask = Task { @MainActor in
            var i = Int.random(in: 0..<10)
            var fixed = false
            #if targetEnvironment(simulator)
            if UserDefaults.standard.object(forKey: "PickerEmote") != nil { i = UserDefaults.standard.integer(forKey: "PickerEmote"); fixed = true }
            #endif
            while !Task.isCancelled, pick == character, step != .pick {
                try? await Task.sleep(nanoseconds: fixed ? 4_000_000_000 : UInt64(Double.random(in: 4.0...6.5) * 1_000_000_000))
                guard !Task.isCancelled, pick == character, step != .pick, !celebrating else { continue }
                let list: [StageMove] = naming ? [pickedCand?.traits.personality.emote ?? .blink, .blink] : SpeciesInfo.of(character).emotes
                perform(list[i % list.count]); if !fixed { i += 1 }
            }
        }
    }

    /// The pick page: every 3.5-5.5 s one Jelbie shows its personality (round-robin until one is picked, then the picked one; the others blink).
    private func startRowEmotes() {
        emoteTask?.cancel()
        emoteTask = Task { @MainActor in
            var turn = 0
            while !Task.isCancelled, step == .pick {
                try? await Task.sleep(nanoseconds: UInt64(Double.random(in: 3.5...5.5) * 1_000_000_000))
                guard !Task.isCancelled, step == .pick, !celebrating, candidates.count == 3 else { continue }
                let i = tapped ? (picked ?? turn % 3) : turn % 3
                turn += 1
                perform(candidates[i].traits.personality.emote, slot: PickerRow.slot(ofCandidate: i), calm: reduce)
                if tapped { for j in 0..<3 where j != i { perform(.blink, slot: PickerRow.slot(ofCandidate: j), calm: reduce) } }
            }
        }
    }

    /// A tap on one of the three: it hops in place with a chirp (the other two give a small happy face); its details fill the card.
    private func pickCandidate(_ i: Int) {
        guard step == .pick, candidates.indices.contains(i) else { return }
        AudioHub.shared.uiTap()
        tapped = true
        let c = candidates[i]
        withAnimation(reduce ? nil : .spring(response: 0.35, dampingFraction: 0.7)) { picked = i }
        let t = c.traits
        AccessibilityNotification.Announcement("\(t.personality.title). \(t.personality.blurb) Favourite snack \(snackInfo(t.snack).name). \(shadeInfo(c).label) \(shadeInfo(c).value).").post()
        guard let m = stageModel, !m.paused else { return }
        let slot = PickerRow.slot(ofCandidate: i)
        if reduce { m.care.brainFor(slot)?.blinkRequested = true }
        else {
            m.care.previewHop(slot)
            AudioHub.shared.chirp(jelly: slot, .happy, src: "pick")
        }
        var k = 0
        for j in 0..<3 where j != i {
            k += 1
            let other = PickerRow.slot(ofCandidate: j), delay = UInt64(k) * 120_000_000
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: delay)
                guard step == .pick, stageModel === m, let b = m.care.brainFor(other) else { return }
                b.face(.happy, hold: 1.2); b.blinkRequested = true
            }
        }
    }

    /// Asks the stage's Jelbie in `slot` for a move (when it is free to take one). `calm`: Reduce Motion, only blinks and faces.
    private func perform(_ move: StageMove, slot: Int = 0, calm: Bool = false) {
        guard let m = stageModel, !m.paused, let b = m.care.brainFor(slot) else { return }
        if !Self.springArmOld, step == .species, waveBusy(m, slot: slot) { if case .blink = move {} else { return } }          // (nothing but a blink cuts into the hello wave)
        var move = move
        // every picker stage: front-facing moves only (a turning idle would show his back or tail)
        if case .idle(let k) = move, Self.turningIdles.contains(k) { move = .hop }
        if calm { switch move { case .idle, .hop: move = .blink; default: break } }
        switch move {
        case .blink: b.blinkRequested = true
        case .face(let f): b.face(f, hold: 1.6)
        case .hop:
            if b.idleState.kind != nil { return }          // (a move the player tapped is never cut short by an automatic hop)
            m.care.previewHop(slot); refaceSoon(m)
        case .idle(let k):
            guard b.commandedIdle == nil, b.idleState.kind == nil, case .none = b.script else { return }
            if k == .flapHop, b.feature != .wings || b.wingsFolded { m.care.previewHop(slot); return }
            b.commandedIdle = k
            refaceSoon(m)
        }
    }

    /// Idles that turn the body away from the camera.
    private static let turningIdles: Set<IdleKind> = [.tail, .tailThump, .tailHug, .legSpin, .window, .peek, .hmph, .look]

    /// After a move on any picker step the Jelbie ends facing the camera again.
    private func refaceSoon(_ m: MelonModel) {
        Task { @MainActor in
            // polls until the move is over (a long idle must not be cut short), then steps round to face the camera; a later tap starts its own poll
            for _ in 0..<40 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard stageModel === m, !m.paused else { return }
                if let b = m.care.brainFor(0), b.idleState.kind != nil || { if case .none = b.script { return false }; return true }() { continue }
                m.care.brainFor(0)?.previewSettle()          // a move that travelled walks back to the mark first
                m.care.previewFaceCamera()
            }
        }
    }

    // MARK: bring home

    /// Takes the price: nothing is paid unless the creature really has a place (home, or Camp when home is full; the saved lists are re-read, the screen's copies may be old),
    /// and only once. False = nothing was spent.
    @discardableResult
    static func pay(_ p: Int, wallet: DropsWallet, defaults d: UserDefaults = .standard) -> Bool {
        guard StartFlow.canPlaceNew(d) else { return false }
        return p <= 0 || wallet.spend(p)
    }

    private func bringHome() {
        guard !celebrating, let c = pickedCand, canAdopt(c), let p = price(for: c) else { return }
        name = finalName
        if mode != .first, !Self.pay(p, wallet: wallet) { return }          // the coins go once, and only when the creature really has a place
        nameFocused = false
        emoteTask?.cancel()
        withAnimation(.easeIn(duration: 0.2)) { celebrating = true }
        // the one he was shown is the one he keeps: his colour shade (nil = the classic one) and his personality go with him; StartFlow.bringHome adopts them under his new instance id
        let result = AdoptionResult(species: pick, name: name, variant: c.variant, traits: c.traits)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            done(result)
        }
    }
}

/// The small "bring home" moment: sparkles and hearts float up over the Jelbie.
struct Celebration: View {
    let name: String
    var toCamp = false
    /// Placed mode (every layout the Spring draws normally): `captionY` is the line's centre y, `captionX` its centre x (nil: the middle of `stageWidth`), `captionW` the most width it may take. The sparkles stay over the
    /// Jelmiko's column (`stageWidth`; nil = the whole window). Nothing placed (large text, small windows): the line sits in the middle of the window.
    var stageWidth: CGFloat? = nil
    var captionY: CGFloat? = nil
    var captionX: CGFloat? = nil
    var captionW: CGFloat? = nil
    /// The iPad card scale applied to the line's type (1 on a phone).
    var fontScale: CGFloat = HUDLayout.padCardScale(size: HUDLayout.padWindowSize)
    /// Test hook: the line's frame in the window.
    var probe: ((CGRect) -> Void)? = nil
    @State private var go = false

    /// How the line is set for a given width: one line at 28 pt (x the iPad scale), shrinking to 0.75 of that, then two balanced lines (down to 20 pt x scale). `height` is what the line takes, shadow included.
    struct Fit: Equatable { var size: CGFloat; var text: String; var lines: Int; var height: CGFloat }
    private static func font(_ size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .black)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
    }
    private static func width(_ s: String, _ size: CGFloat) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: font(size)]).width) }
    static func fit(text: String, width avail: CGFloat, scale: CGFloat = 1) -> Fit {
        func eff(_ base: CGFloat) -> CGFloat { JFont.scaledSize(base * scale) }
        func height(_ size: CGFloat, _ lines: Int) -> CGFloat { ceil(font(size).lineHeight) * CGFloat(lines) + 4 }
        for base in stride(from: 28.0, through: 21.0, by: -1.0) {
            let size = eff(base)
            if width(text, size) <= avail { return Fit(size: size, text: text, lines: 1, height: height(size, 1)) }
        }
        let words = text.split(separator: " ").map(String.init)
        var best: (String, String)? = nil, bestW = CGFloat.greatestFiniteMagnitude
        if words.count > 1 {
            for k in 1..<words.count where Int(words[k]) == nil {          // (never a number alone at the start of the second line: "Misty 2" stays together)
                let l = words[..<k].joined(separator: " "), r = words[k...].joined(separator: " ")
                let w = max(width(l, 24), width(r, 24))
                if w < bestW { bestW = w; best = (l, r) }
            }
        }
        let two = best.map { $0.0 + "\n" + $0.1 } ?? text
        for base in [24.0, 22.0, 20.0] {
            let size = eff(base)
            if two.split(separator: "\n").allSatisfy({ width(String($0), size) <= avail }) { return Fit(size: size, text: two, lines: 2, height: height(size, 2)) }
        }
        let size = eff(20)
        return Fit(size: size, text: two, lines: 2, height: height(size, 2))
    }

    private var text: String { SpringStates.celebrationText(name: name, toCamp: toCamp) }
    var body: some View {
        ZStack {
            Color.white.opacity(go ? 0 : 0.5).ignoresSafeArea()
            if let y = captionY, let w = captionW {
                if let sw = stageWidth { burst.frame(width: sw).frame(maxWidth: .infinity, alignment: .leading) } else { burst }
                placedCaption(width: w).position(x: captionX ?? (stageWidth ?? 0) / 2, y: y)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ZStack { burst; caption }
            }
        }
        .allowsHitTesting(true)
        .onAppear { go = true }
        .accessibilityElement(children: .combine)
    }
    private func placedCaption(width: CGFloat) -> some View {
        let f = Self.fit(text: text, width: width, scale: fontScale)
        return Text(f.text).font(.system(size: f.size, weight: .black, design: .rounded)).foregroundStyle(SK.cream)
            .lineLimit(f.lines).multilineTextAlignment(.center).fixedSize()
            .shadow(color: SK.ink.opacity(0.7), radius: 4, y: 2)
            .scaleEffect(go ? 1 : 0.6).animation(.spring(response: 0.5, dampingFraction: 0.9), value: go)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe?($0) }
    }
    /// The middle-of-the-window line (large text, small windows): as it always was.
    private var caption: some View {
        PadScaled(scale: HUDLayout.padCardScale(size: HUDLayout.padWindowSize)) {          // iPad: the phone-sized line drawn at the card scale (1 on a phone)
        Text(text).font(SK.font(28, .black)).foregroundStyle(SK.cream)
            .shadow(color: SK.ink.opacity(0.7), radius: 4, y: 2).multilineTextAlignment(.center).padding(.horizontal, 24)
        }
            .scaleEffect(go ? 1 : 0.6).animation(.spring(response: 0.5, dampingFraction: 0.6), value: go)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe?($0) }
    }
    private var burst: some View {
        ZStack {
            ForEach(0..<16, id: \.self) { i in
                let a = Double(i) / 16 * 2 * .pi
                Image(systemName: i % 3 == 0 ? "sparkle" : "heart.fill")
                    .font(.system(size: CGFloat(18 + (i % 4) * 5), weight: .black))
                    .foregroundStyle(i % 3 == 0 ? SK.honeyDeep : SK.pink)
                    .offset(x: go ? CGFloat(cos(a)) * 150 : 0, y: go ? CGFloat(sin(a)) * 150 - 80 : 20)
                    .opacity(go ? 0 : 1).scaleEffect(go ? 1.2 : 0.4)
                    .animation(.easeOut(duration: 1.5).delay(Double(i % 4) * 0.06), value: go)
            }
        }
    }
}

/// A soft, pulsing jelly silhouette in the page's colour with a small spinner: stands on the pedestal while the 3D Jelbie builds.
private struct StagePlaceholder: View {
    let color: Color
    let calm: Bool
    @State private var pulse = false
    var body: some View {
        ZStack {
            Ellipse().fill(Color.black.opacity(0.08)).frame(width: 110, height: 16).offset(y: 52)
            RoundedRectangle(cornerRadius: 54, style: .continuous).fill(color.opacity(pulse ? 0.5 : 0.32))
                .overlay(RoundedRectangle(cornerRadius: 54, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 2))
                .frame(width: 104, height: 100).scaleEffect(pulse ? 1.04 : 0.98, anchor: .bottom).offset(y: -2)
            ProgressView().tint(SK.ink.opacity(0.55)).offset(y: -4)
        }
        .onAppear { if !calm { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } } }
    }
}

/// Four jelly dots that bounce in a wave (the Jelly Spring loading cover).
private struct SpringLoaderDots: View {
    let colors: [Color]
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            HStack(spacing: 12) {
                ForEach(0..<min(4, colors.count), id: \.self) { i in
                    let w = abs(sin(t * 3.2 - Double(i) * 0.7))
                    Circle().fill(colors[i]).frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 2))
                        .scaleEffect(x: 1 + 0.12 * (1 - w), y: 1 - 0.12 * (1 - w), anchor: .bottom)
                        .offset(y: -CGFloat(w) * 14)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
