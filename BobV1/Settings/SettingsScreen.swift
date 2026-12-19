//
//  SettingsScreen.swift
//  The gear's full Settings screen, in the themed title-screen style: Appearance (theme colour with a live mini title screen), Sound,
//  Accessibility, Voice and listening, Game (main menu, watch the opening, reset save) and About. One column in portrait, two in landscape.
//  Everything reuses what exists: AudioHub.settings, EarsSettingsRow, AccessibilitySettingsView, StartFlow.
//

import SwiftUI

struct SettingsScreen: View {
    #if DEBUG
    var openStudio: (() -> Void)? = nil          // developer studio: debug builds only
    #endif
    var mainMenu: () -> Void
    var resetSave: () -> Void
    var openPhoto: () -> Void = {}
    var watchOpening: () -> Void = {}
    var openShop: () -> Void = {}
    var close: () -> Void
    /// The game's care model: the trophy shelf switch reads and writes the same flag as the shelf's card (nil only in previews).
    var care: GameCare? = nil

    @Bindable private var hub = AudioHub.shared
    private var theme = ThemeStore.shared
    @State private var showA11y = DevArgs.enabled && UserDefaults.standard.integer(forKey: "A11yOpen") != 0          // (-SettingsOpen 1 -A11yOpen 1: capture aid, dev-args only)
    @State private var matchIcon = AppIconSwitcher.enabled
    @State private var confirmReset = false
    @State private var tipsAgainLine = false
    @State private var showPrivacy = false
    @State private var showSupport = DevArgs.enabled && UserDefaults.standard.integer(forKey: "SupportOpen") != 0          // (-SettingsOpen 1 -SupportOpen 1: capture aid, dev-args only)
    @State private var followReal = DayClock.shared.followReal
    @AppStorage(HapticSettings.key) private var hapticsOn = true
    @Environment(\.verticalSizeClass) private var vsc
    private var landscape: Bool { vsc == .compact }
    private let ink = CloudTheme.ink

    init(mainMenu: @escaping () -> Void, resetSave: @escaping () -> Void, openPhoto: @escaping () -> Void = {}, watchOpening: @escaping () -> Void = {}, openShop: @escaping () -> Void = {}, care: GameCare? = nil, close: @escaping () -> Void) {
        self.care = care; self.mainMenu = mainMenu; self.resetSave = resetSave; self.openPhoto = openPhoto; self.watchOpening = watchOpening; self.openShop = openShop; self.close = close
    }

    var body: some View {
        let pal = theme.palette
        ZStack {
            pal.bg.ignoresSafeArea()
            if HUDLayout.isPad {          // iPad: the whole page is drawn bigger and fills the display (PadFit.swift); the phone's layout below is untouched
                PadScreen { v in padPage(pal, sideways: v.width > v.height) }
            } else {
            VStack(spacing: 0) {
                header(pal).padReadable(landscape ? 1000 : 680)
                ScrollViewReader { proxy in
                ScrollView {
                    if landscape {
                        HStack(alignment: .top, spacing: 16) {
                            VStack(spacing: 16) { appearance(pal); sound }.frame(maxWidth: .infinity)
                            VStack(spacing: 16) { accessibility; voice; game.id("settings-game-card"); about }.frame(maxWidth: .infinity)
                        }
                        .padding(16)
                    } else {
                        VStack(spacing: 16) { appearance(pal); sound; accessibility; voice; game.id("settings-game-card"); about }
                            .padding(16)
                    }
                }
                .onAppear { scrollGameIfAsked(proxy) }
                }
                .padReadable(landscape ? 1000 : 680)          // iPad: a centred readable column (no-op on iPhone)
            }
            }
            if confirmReset { resetCard }
        }
        .animation(.easeInOut(duration: 0.4), value: theme.selection)
        .animation(.easeInOut(duration: 0.2), value: confirmReset)
        .tipHold("settings")          // no tip card over Settings
        .sheet(isPresented: $showA11y) {
            AccessibilitySettingsView { showA11y = false }.padSheetSizing().presentationBackground(SK.cream)          // iPad: a proper page-sized sheet (the default form sheet opened as a small box); no-op on iPhone
        }
        .sheet(isPresented: $showPrivacy) { PrivacyPage { showPrivacy = false }.padSheetSizing().presentationBackground(SK.cream) }
        .sheet(isPresented: $showSupport) { SupportPage { showSupport = false }.padSheetSizing().presentationBackground(SK.cream) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings-screen")
        .accessibilityAction(.escape) { close() }
    }

    /// Capture aid (-SettingsOpen 1 -SettingsScrollGame 1: dev args only): scroll the Game card into view.
    private func scrollGameIfAsked(_ proxy: ScrollViewProxy) {
        if DevArgs.enabled && UserDefaults.standard.integer(forKey: "SettingsScrollGame") != 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { proxy.scrollTo("settings-game-card", anchor: .center) }
        }
    }

    /// iPad: the header and the cards in the design window `PadScreen` hands over (the real window / the pad scale): the cards run the width of the window (20 pt margins), one column
    /// in portrait; sideways two columns of about equal height (Appearance, Sound, Accessibility, Voice | Game, About). Reading order stays the portrait order.
    private func padPage(_ pal: ThemePalette, sideways: Bool) -> some View {
        VStack(spacing: 0) {
            header(pal)
            ScrollViewReader { proxy in
            ScrollView {
                if sideways {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(spacing: 20) { appearance(pal); sound; accessibility; voice }.frame(maxWidth: .infinity)
                        VStack(spacing: 20) { game.id("settings-game-card"); about }.frame(maxWidth: .infinity)
                    }
                    .padding(20)
                } else {
                    VStack(spacing: 20) { appearance(pal); sound; accessibility; voice; game.id("settings-game-card"); about }
                        .padding(20)
                }
            }
            .onAppear { scrollGameIfAsked(proxy) }
            }
        }
    }

    // MARK: pieces

    private func header(_ pal: ThemePalette) -> some View {
        HStack {
            Text("Settings").font(CloudTheme.font(28, .heavy)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.5)
                .padding(.horizontal, 18).frame(minHeight: 44)
                .background(Capsule().fill(Color.white).shadow(color: pal.lip, radius: 0, y: 3))          // readable on every theme colour (white on the pastel themes was not)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { AudioHub.shared.uiTap(); close() } label: {
                Text("Done").font(CloudTheme.font(18, .heavy)).foregroundStyle(pal.continueText)
                    .padding(.horizontal, 20).frame(minHeight: 44)
                    .background(Capsule().fill(Color.white).shadow(color: pal.lip, radius: 0, y: 4))
            }
            .accessibilityIdentifier("settings-done")
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
    }

    private func card<C: View>(_ title: String, _ symbol: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label { Text(title).font(CloudTheme.font(20, .bold)) } icon: { Image(systemName: symbol) }
                .foregroundStyle(ink).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cloudCard(radius: 26)
    }

    private func appearance(_ pal: ThemePalette) -> some View {
        card("Appearance", "paintpalette") {
            HStack(alignment: .top, spacing: 16) {
                ThemeMiniPreview(palette: pal).frame(width: 96, height: 210).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text("Theme Colour").font(CloudTheme.font(15, .semibold)).foregroundStyle(ink.opacity(0.8))
                        Spacer(minLength: 4)
                        ThemeIconView(preset: theme.currentPreset).frame(width: 56, height: 56)
                            .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
                            .accessibilityLabel("App icon preview")
                    }
                    if HUDLayout.isPad {          // iPad: all eight in one row when they fit, else two even rows of four (the adaptive grid left 6 + 2)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) { ForEach(ThemePreset.allCases) { p in swatch(p) } }
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                                ForEach(ThemePreset.allCases) { p in swatch(p) }
                            }
                        }
                    } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 10)], spacing: 10) {
                        ForEach(ThemePreset.allCases) { p in swatch(p) }
                    }
                    }
                    Toggle(isOn: $matchIcon) {
                        Text("Match App Icon to Theme").font(CloudTheme.font(15, .semibold)).foregroundStyle(ink)
                    }
                    .tint(pal.newGame)
                    .onChange(of: matchIcon) { _, on in AppIconSwitcher.enabled = on; if on { AppIconSwitcher.apply(theme.currentPreset) } }
                    .accessibilityIdentifier("theme-match-icon")
                }
                .frame(maxHeight: HUDLayout.isPad ? .infinity : nil)          // iPad: the controls sit centred beside the preview picture (no empty strip under them); iPhone: no change
            }
        }
    }

    private func swatch(_ p: ThemePreset) -> some View {
        let on = theme.preset == p
        return Button { AudioHub.shared.uiTap(); theme.choose(p) } label: {
            Circle().fill(Color(hex: p.hex)).frame(width: 44, height: 44)
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                .overlay(Circle().strokeBorder(ink, lineWidth: on ? 3 : 0).padding(-3))
                .overlay { if on { Image(systemName: "checkmark").font(.system(size: 16, weight: .black)).foregroundStyle(.white).shadow(radius: 1) } }
                .frame(minWidth: 52, minHeight: 52)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.title)
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityIdentifier("theme-\(p.rawValue)")
    }

    private var sound: some View {
        card("Sound", "speaker.wave.2.fill") {
            slider("Music", on: $hub.settings.musicOn, volume: $hub.settings.musicVolume, id: "music")
            HStack {
                Label(hub.nowPlaying.line, systemImage: "music.note").font(CloudTheme.font(14, .medium)).foregroundStyle(ink.opacity(0.8)).lineLimit(2)
                Spacer(minLength: 8)
                Button { hub.skipTrack() } label: {
                    let can = hub.nowPlaying.canSkip          // (a solid dark pill with white text when it works, a solid pale pill with dark text when not: never a faded copy)
                    Label("Skip", systemImage: "forward.fill").font(CloudTheme.font(14, .bold)).foregroundStyle(can ? Color.white : CloudTheme.caption)
                        .padding(.horizontal, 12).frame(minHeight: 36).background(Capsule().fill(can ? CloudTheme.buttonBottom : CloudTheme.mist))
                        .overlay(Capsule().strokeBorder(CloudTheme.caption.opacity(can ? 0 : 0.35), lineWidth: 1))
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!hub.nowPlaying.canSkip)
                .accessibilityLabel("Skip song").accessibilityIdentifier("settings-skip")
            }
            slider("Sound Effects", on: $hub.settings.sfxOn, volume: $hub.settings.sfxVolume, id: "sfx")
            Text("Jelmiko voices follow the sound effects volume.").font(CloudTheme.font(12, .regular)).foregroundStyle(CloudTheme.caption)
            Toggle("Haptics", isOn: $hapticsOn)
                .font(CloudTheme.font(16, .semibold)).foregroundStyle(ink).tint(theme.controlAccent).frame(minHeight: 44)
                .accessibilityIdentifier("settings-haptics-toggle")
        }
    }

    private func slider(_ title: String, on: Binding<Bool>, volume: Binding<Float>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(title, isOn: on).font(CloudTheme.font(16, .semibold)).foregroundStyle(ink).tint(theme.controlAccent)
                .accessibilityIdentifier("settings-\(id)-toggle")
            Slider(value: volume, in: 0...1).tint(theme.controlAccent).disabled(!on.wrappedValue)
                .accessibilityLabel("\(title) volume").accessibilityIdentifier("settings-\(id)-volume")
        }
    }

    private var accessibility: some View {
        card("Accessibility", "accessibility") {
            Button { AudioHub.shared.uiTap(); showA11y = true } label: {
                HStack { Text("Accessibility Settings"); Spacer(); Image(systemName: "chevron.right") }
                    .font(CloudTheme.font(16, .semibold)).foregroundStyle(ink).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("settings-accessibility")
        }
    }

    private var voice: some View {
        card("Voice and Listening", "ear.fill") {
            EarsSettingsRow(ears: .shared, tight: false, goShop: openShop)
        }
    }

    private var game: some View {
        card("Game", "gamecontroller") {
            actionRow("Photo Mode", "camera", id: "photo-button", action: openPhoto)
            actionRow("Main Menu", "house", id: "settings-main-menu", action: mainMenu)
            actionRow("Watch the Opening", "sparkles", id: "settings-watch-opening", action: watchOpening)
            actionRow("Replay Tutorial", "graduationcap", id: "settings-replay-tutorial") {          // the home walkthrough again, over the room (nothing is written to the save)
                let n = care?.jellies.first?.name ?? ""
                close()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Tutorial.shared.replayFromSettings(name: n) }          // after the Settings cover is gone
            }
            actionRow("Show Tips Again", "lightbulb", id: "settings-tips-again") { TipBook.shared.resetFlags(); tipsAgainLine = true; DispatchQueue.main.asyncAfter(deadline: .now() + 3) { tipsAgainLine = false } }
            if tipsAgainLine {
                Text("Tips will show again.").font(CloudTheme.font(13, .medium)).foregroundStyle(ink.opacity(0.75)).accessibilityIdentifier("settings-tips-again-line")
            }
            #if DEBUG
            if let openStudio { actionRow("Studio", "slider.horizontal.3", id: "settings-studio", action: openStudio) }
            #endif
            if let care {
                Toggle("Show Trophy Shelf in the Room", isOn: Binding(get: { care.race.trophies.caseVisible }, set: { care.setTrophyCase(visible: $0) }))
                    .font(CloudTheme.font(16, .semibold)).foregroundStyle(ink).tint(theme.controlAccent).frame(minHeight: 44)
                    .accessibilityIdentifier("settings-trophy-shelf-toggle")
            }
            Toggle("Follow Real Clock", isOn: Binding(get: { followReal }, set: { followReal = $0; DayClock.shared.setFollowReal($0) }))
                .font(CloudTheme.font(16, .semibold)).foregroundStyle(ink).tint(theme.controlAccent).frame(minHeight: 44)
                .accessibilityIdentifier("settings-follow-real-clock")
            Text(followReal ? "Day and night follow your device's clock." : "One game hour is one real minute. Day \(DayClock.shared.day) so far. You can also skip the night with the moon button.")
                .font(CloudTheme.font(13, .medium)).foregroundStyle(ink.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
            Button { AudioHub.shared.uiTap(); confirmReset = true } label: {
                Label("Reset Save", systemImage: "trash").font(CloudTheme.font(16, .bold)).foregroundStyle(Color(hex: 0xB3261E))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().strokeBorder(Color(hex: 0xB3261E), lineWidth: 2))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain).accessibilityIdentifier("settings-reset")
        }
    }

    private func actionRow(_ title: String, _ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button { AudioHub.shared.uiTap(); action() } label: {
            HStack { Image(systemName: symbol); Text(title); Spacer(); Image(systemName: "chevron.right") }
                .font(CloudTheme.font(16, .semibold)).foregroundStyle(ink).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
    }

    private var about: some View {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return card("About", "info.circle") {
            Text("Jelmiko").font(CloudTheme.font(18, .heavy)).foregroundStyle(ink)
            Text("Version \(v) (\(b))").font(CloudTheme.font(14, .medium)).foregroundStyle(ink.opacity(0.75))
            if DayClock.shared.showsDay { Text("Day \(DayClock.shared.day)").font(CloudTheme.font(14, .medium)).foregroundStyle(ink.opacity(0.75)) }
            actionRow("Privacy", "hand.raised", id: "settings-privacy") { showPrivacy = true }
            actionRow("Help & Support", "questionmark.circle", id: "settings-support") { showSupport = true }
            Text("Made with love.").font(CloudTheme.font(14, .medium)).foregroundStyle(ink.opacity(0.75))
            Text("Everything stays on this device. No accounts. Plays offline.").font(CloudTheme.font(14, .medium)).foregroundStyle(ink.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var resetCard: some View {
        ZStack {
            PopupScrim(catchesTouches: true).onTapGesture { confirmReset = false }
            if HUDLayout.isPad {          // iPad: iPad-sized and centred on the screen (PadFit.swift); the phone keeps the scrolling card below
                GeometryReader { geo in
                    resetCardBody(width: min(340, geo.size.width - 48))
                        .padCard(window: geo.size, maxShare: CGSize(width: 0.92, height: 0.92), scrolls: true, centered: true)
                        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
                }
            } else {
            ScrollView {
            resetCardBody(width: nil).padding(24)
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)          // large text / landscape: the card scrolls instead of clipping its buttons
            }
        }
        .transition(.opacity)
    }

    private func resetCardBody(width: CGFloat?) -> some View {
        VStack(spacing: 12) {
            Text("Reset Your Save?").font(CloudTheme.font(24, .bold)).foregroundStyle(ink).accessibilityAddTraits(.isHeader)
            Text("Your Jelmiko, JellyCoins and items will be gone for good. Press and hold the red button to confirm.")
                .font(CloudTheme.font(15, .medium)).foregroundStyle(ink.opacity(0.85)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HoldToConfirm(title: "Hold to Reset") { confirmReset = false; resetSave() }
            Button("Keep My Save") { confirmReset = false }
                .buttonStyle(JellyButtonStyle(.primary, size: 18, minHeight: 48)).accessibilityIdentifier("settings-reset-cancel")
        }
        .padding(20).frame(maxWidth: width == nil ? 340 : nil).frame(width: width).cloudCard(radius: 30).popupGlow(cornerRadius: 30)
    }
}

#if DEBUG
extension SettingsScreen {
    /// Debug builds only: adds the developer Studio row.
    func developerStudio(_ open: @escaping () -> Void) -> SettingsScreen { var c = self; c.openStudio = open; return c }
}
#endif

/// A small live picture of the title screen in the given palette.
struct ThemeMiniPreview: View {
    let palette: ThemePalette
    var body: some View {
        let k: CGFloat = 96 / 440
        ZStack {
            TitleBackdrop(still: true, size: CGSize(width: 440, height: 956), landscape: false, palette: palette)
                .frame(width: 440, height: 956)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: 96, height: 956 * k, alignment: .topLeading)
            Image("JelbiesLogo").resizable().scaledToFit().themedLogo().frame(width: 364 * k)
                .shadow(color: palette.shadow, radius: 0, y: 7 * k)
                .position(x: 48, y: 250 * k)
            VStack(spacing: 6 * k) {
                Capsule().fill(Color.white).frame(width: 300 * k, height: 74 * k).shadow(color: palette.lip, radius: 0, y: 8 * k)
                Capsule().fill(palette.newGame).overlay(Capsule().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                    .frame(width: 300 * k, height: 62 * k).shadow(color: palette.lip, radius: 0, y: 6 * k)
            }
            .position(x: 48, y: 500 * k)
        }
        .frame(width: 96, height: 956 * k)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CloudTheme.jelly, lineWidth: 2))
    }
}
