//
//  VoiceHUD.swift
//  Voice v1 UI: the hold-to-talk mic button (bottom-left) with its one-time tip, the trick book button + sheet, and the screen-edge glow that
//  shows while he listens. The glow is a flat UI effect in Bob's tint (like the thought bubble); Bob himself stays 3D. Nothing here shows what
//  was heard: the trick book lists only the player's own bound words.
//

import SwiftUI

/// Press-and-hold mic. A plain view with a zero-distance drag (a Button cannot hold). Slashed when the mic is unusable (a tap opens the book
/// instead); a progress ring while the speech assets download.
struct VoiceMicButton: View {
    let voice: VoiceCoordinator
    var openBook: () -> Void
    /// The tutorial asks for a word: a gentle ring breathes around the button (static under Reduce Motion).
    var pulse = false
    @State private var down = false
    @State private var breathe = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func micLabel(slashed: Bool, name: String) -> String {
        if slashed { return "Microphone unavailable. Tap to see why" }
        return VoiceCoordinator.tapMode ? "Talk to \(name)" : "Hold to talk to \(name)"
    }
    static func micHint(slashed: Bool) -> String {
        if slashed { return "" }
        return VoiceCoordinator.tapMode ? "Double tap to start talking, double tap again to stop" : "Press and hold, then say a word or a command"
    }

    var body: some View {
        let slashed = voice.micUnusable
        let listening = voice.isListening || (down && !slashed)       // pressed state on the very frame of touch-down
        let lvl = CGFloat(voice.level)
        var progress: Double?
        if case .needsDownload(let p) = voice.availability { progress = p }
        return Image(systemName: slashed ? "mic.slash.fill" : "mic.fill")
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(listening ? Color.white : Color(red: 0.42, green: 0.34, blue: 0.30))
            .frame(width: 44, height: 44)
            .background(Circle().fill(listening ? FocusStyle.pink : Color.clear).opacity(0.94))
            .frame(width: HUDTuning.railWidth, height: HUDTuning.railRow)
            .overlay {
                if let p = progress {
                    Circle().trim(from: 0, to: max(0.05, p)).stroke(FocusStyle.pink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(1.5)
                }
            }
            .background {
                // live-level halo: 1.0x ... 1.25x with the voice
                if listening {
                    Circle().fill(FocusStyle.pink.opacity(0.18 + 0.22 * lvl))
                        .scaleEffect(1.0 + 0.25 * lvl)
                        .animation(.easeOut(duration: 0.08), value: voice.level)
                }
            }
            .overlay {
                if pulse, !listening {
                    Circle().strokeBorder(FocusStyle.pink.opacity(breathe ? 0.15 : 0.7), lineWidth: 3)
                        .scaleEffect(breathe && !reduceMotion ? 1.45 : 1.08)
                        .allowsHitTesting(false)
                        .onAppear {
                            guard !reduceMotion else { return }
                            withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { breathe = true }
                        }
                        .onDisappear { breathe = false }
                }
            }
            .overlay(alignment: .top) {
                if listening { VoiceBars(level: voice.level).offset(y: -26).allowsHitTesting(false) }
            }
            .scaleEffect(listening ? 1.12 : 1)
            .contentShape(Circle())
            .modifier(MicInput(voice: voice, openBook: openBook, slashed: slashed, listening: listening, down: $down))
    }
}

/// Five small bars that bounce with the live level (they keep moving under Reduce Motion: they are the listening confirmation).
struct VoiceBars: View {
    let level: Float
    var id = "voice-bars"
    private static let weights: [CGFloat] = [0.55, 0.85, 1.0, 0.8, 0.6]
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                Capsule().fill(FocusStyle.pink)
                    .frame(width: 4, height: 4 + 14 * CGFloat(level) * Self.weights[i])
            }
        }
        .frame(height: 18, alignment: .bottom)
        .animation(.easeOut(duration: 0.08), value: level)
        .accessibilityElement()
        .accessibilityIdentifier(id)
        .accessibilityHidden(true)          // decoration of the "listening" state (the mic and the glow say it)
    }
}

/// "Hold to talk": a one-time tip beside the mic (UI chrome). `-VoiceReset 1` shows it again.
struct VoiceTip: View {
    static let key = "VoiceTipSeen"
    let voice: VoiceCoordinator
    @State private var shown = UserDefaults.standard.integer(forKey: VoiceTip.key) == 0 || UserDefaults.standard.bool(forKey: "VoiceReset")
    @State private var visible = true
    /// "Hold" the mic, or "Tap" it in tap-to-talk mode (Accessibility setting, VoiceOver, Switch Control).
    static func text(tapMode: Bool) -> String { tapMode ? "Tap the mic to talk" : "Hold the mic to talk" }

    /// A line on the one message bar (UI/GameMessageCenter.swift), not a pill over the left rail.
    var body: some View {
        Color.clear.frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true)
            .task(id: shown && voice.openCount == 0 && !FirstDayTour.shared.holdsGame) {
                guard shown, voice.openCount == 0, !FirstDayTour.shared.holdsGame else { return }
                try? await Task.sleep(nanoseconds: 600_000_000)
                GameMessageCenter.shared.post(Self.text(tapMode: VoiceCoordinator.tapMode), priority: .chatty, identifier: "voice-tip", sticky: GameMessageCenter.hintsSticky,
                                              onShown: { UserDefaults.standard.set(1, forKey: VoiceTip.key) })          // (seen only once it was on the bar, not when replaced or dropped from the queue)
                if GameMessageCenter.hintsSticky {          // stays until the mic is used
                    var waited = 0.0
                    while !Task.isCancelled, waited < 60, voice.openCount == 0, voice.mode.phase == .idle { try? await Task.sleep(nanoseconds: 250_000_000); waited += 0.25 }
                    GameMessageCenter.shared.dismiss(identifier: "voice-tip")
                }
            }
    }
}

/// Edge glow in Bob's tint, pulsing with the (smoothed) mic level; static under Reduce Motion. Never takes touches.
/// Four edge gradients, no blur: a full-screen Gaussian blur is an offscreen pass (plus a first-use shader compile) that cost the first glow
/// frames on a phone. It exists exactly while `isListening && micLive`, with no transition or animation either way (a fade reads as lag).
struct VoiceGlow: View {
    let voice: VoiceCoordinator
    let care: GameCare
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if voice.isListening && voice.micLive {          // the glow waits for the mic's first real buffer (the pressed state is instant)
                let c = ThemeStore.shared.currentPreset.glowColor          // the player's theme colour (reading it here follows a Settings change live)
                let k = reduceMotion ? 0.35 : 0.15 + 0.85 * Double(voice.mode.glowLevel)     // calm at silence, clearly moving with speech
                let w = CGFloat(46 + 50 * k)
                let strong = c.opacity(0.62 + 0.36 * k)
                ZStack {
                    VStack { LinearGradient(colors: [strong, c.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: w); Spacer() }
                    VStack { Spacer(); LinearGradient(colors: [strong, c.opacity(0)], startPoint: .bottom, endPoint: .top).frame(height: w) }
                    HStack { LinearGradient(colors: [strong, c.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: w); Spacer() }
                    HStack { Spacer(); LinearGradient(colors: [strong, c.opacity(0)], startPoint: .trailing, endPoint: .leading).frame(width: w) }
                    VStack { Spacer(); VoiceBars(level: voice.level, id: "voice-glow-bars").padding(.bottom, 56) }       // the level bars, for the gesture path too
                }
                .ignoresSafeArea()
                .onAppear { voice.glowAppeared() }
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("voice-glow")
                .accessibilityLabel("\(voice.subjectName) is listening")
            }
        }
        .allowsHitTesting(false)
        .transaction { $0.animation = nil }                                  // appears and disappears on the frame of the state change
    }
}

/// Small round button that opens the trick book (next to the mic).
struct VoiceBookButton: View {
    let action: () -> Void
    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
            action()
        } label: {
            Image(systemName: "book.closed.fill")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(Color(red: 0.42, green: 0.34, blue: 0.30))
                .frame(width: HUDTuning.railWidth, height: HUDTuning.railRow).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("voice-tricks")
        .accessibilityLabel("Tricks")
        .accessibilityShowsLargeContentViewer { Label("Tricks", systemImage: "book.closed.fill") }
    }
}

// MARK: - Trick book

/// What this Jelbie knows: his name and nicknames, and one row per trick he can do (icon, name, stars, whose trick it is, the word to say).
/// Tapping a row has him do it now; "Type a command" sends the word without the microphone. Tricks are bought in the Shop (no teaching).
struct VoiceTrickBook: View {
    let voice: VoiceCoordinator
    var close: () -> Void
    @State private var drafts: [Int: String] = [:]
    @State private var typedWord = ""

    static func symbol(_ t: VoiceTrick) -> String {
        let s: String
        switch t {
        case .sit: s = "arrow.down.to.line"; case .jacks: s = "figure.jumprope"; case .run: s = "figure.run"
        case .flip: s = "figure.gymnastics"; case .look: s = "eye.fill"; case .come: s = "arrow.down.circle.fill"
        case .spin: s = "arrow.triangle.2.circlepath"; case .hop: s = "arrow.up.circle.fill"
        case .showOff: s = "crown.fill"; case .strut: s = "figure.walk.motion"; case .sing: s = "music.note"; case .hula: s = "figure.dance"; case .superSpring: s = "arrow.up.to.line.circle.fill"; case .corkscrew: s = "tornado"; case .oneLegSpin: s = "figure.skating"
        case .moonwalk: s = "moon.stars.fill"; case .backBounce: s = "figure.fall"; case .headstand: s = "figure.yoga"
        case .bow: s = "person.fill.turn.down"; case .bellyDrum: s = "circle.circle.fill"; case .dizzySpin: s = "sparkles"; case .hug: s = "heart.fill"
        }
        return UIImage(systemName: s) != nil ? s : "star.fill"
    }
    private var typedSection: some View {
        HStack(spacing: 8) {
            TextField("Type a command, like sit or spin", text: $typedWord, prompt: Text("Type a command, like sit or spin").foregroundStyle(FocusStyle.brown.opacity(0.6)))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .playFont(15, .medium)
                .foregroundStyle(FocusStyle.brown).tint(SK.pinkStrong)          // explicit inks: the cream field never turns white-on-cream in Dark Mode
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(Capsule().fill(FocusStyle.cream))
                .submitLabel(.send).onSubmit { sendTyped() }
                .accessibilityIdentifier("voice-typed-field")
            Button { sendTyped() } label: {
                Image(systemName: "paperplane.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(Circle().fill(SK.pinkStrong))
            }
            .buttonStyle(.plain).disabled(VoiceMatcher.normalise(typedWord).isEmpty)
            .accessibilityIdentifier("voice-typed-send").accessibilityLabel("Send this command")
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.75)))
    }
    private func sendTyped() {
        let w = typedWord
        typedWord = ""
        voice.typed(w)          // the same path a spoken command takes
    }

    var body: some View {
        let tr = voice.book          // (W2: the book of the Jelly the teaching is about: the close-up's Jelly)
        let subject = voice.subjectID
        let who = tr.names.displayName(subject)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(who)'s tricks")
                    .font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(FocusStyle.brown)
                Spacer()
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(FocusStyle.brown)
                        .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.75)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("voice-book-close").accessibilityLabel("Close tricks")
            }
            .padding(.leading, 6)
            ScrollView {
                VStack(spacing: 10) {
                    smartVoiceRow
                    ForEach(voice.care?.focus.isActive == true ? [subject] : voice.presentIDs, id: \.self) { nameRow(tr, id: $0) }
                    typedSection
                    ForEach(VoiceTrick.allCases.filter { tr.knows($0) }, id: \.rawValue) { t in trickRow(t, tr) }
                }
                .padding(.bottom, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(16)
        .background(FocusStyle.cream.ignoresSafeArea())
        .accessibilityIdentifier("voice-trickbook")
        .tipScreen("book", delay: 0.6)          // the first-time tip: the first time the book opens (book button or the mic's fallback)
        .accessibilityValue("\(subject)")
    }

    /// Settings: "Smart voice: On (Apple Intelligence)" when the phone understands free phrasing on device, else "Basic" (the rule parser), with why.
    private var smartVoiceRow: some View {
        let state = voice.ai.router.state
        let on = voice.ai.router.smartVoiceOn
        return HStack(spacing: 10) {
            Image(systemName: on ? "sparkles" : "waveform").font(.system(size: 18, weight: .semibold))
                .foregroundStyle(on ? FocusStyle.pink : FocusStyle.brown).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text("Smart voice: \(on ? "On (Apple Intelligence)" : "Basic")")
                    .font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(FocusStyle.brown)
                Text(on ? state.detail : state.detail)
                    .font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(FocusStyle.brown.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.75)))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("smart-voice")
        .accessibilityLabel("Smart voice: \(on ? "On, Apple Intelligence" : "Basic")")
        .accessibilityValue(state.detail)
    }

    private func nameRow(_ tr: VoiceTraining, id: Int) -> some View {
        let name = tr.names.displayName(id)
        let nicks = tr.names.nicknames(for: id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "heart.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(SK.pinkStrong)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Name: \(name)").font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(FocusStyle.brown)
                    Text("\(name) knows it")
                        .font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(FocusStyle.brown.opacity(0.85))
                }
                Spacer()
                Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Color(red: 0.36, green: 0.68, blue: 0.45))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("voice-name")
            .accessibilityLabel("Name: \(name). \(name) knows it")
            if !nicks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(nicks, id: \.self) { n in
                            Button { tr.names.removeNickname(n, for: id) } label: {
                                HStack(spacing: 4) {
                                    Text(n).jFont(13, .semibold)
                                    Image(systemName: "xmark.circle.fill").font(.system(size: 12))
                                }
                                .foregroundStyle(FocusStyle.brown)
                                .padding(.horizontal, 12).frame(minHeight: 44)
                                .background(Capsule().fill(FocusStyle.cream))
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("voice-nickname-\(n)").accessibilityLabel("Nickname \(n). Remove")
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("Add nickname", text: Binding(get: { drafts[id] ?? "" }, set: { drafts[id] = $0 }),
                          prompt: Text("Add nickname").foregroundStyle(FocusStyle.brown.opacity(0.6)))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .jFont(14, .medium)
                    .foregroundStyle(FocusStyle.brown).tint(SK.pinkStrong)
                    .padding(.horizontal, 10).frame(minHeight: 44)
                    .background(Capsule().fill(FocusStyle.cream))
                    .submitLabel(.done).onSubmit { addDraft(tr, id) }
                    .accessibilityIdentifier("voice-nickname-field")
                Button { addDraft(tr, id) } label: {
                    Image(systemName: "plus.circle.fill").font(.system(size: 24)).foregroundStyle(SK.pinkStrong)
                }
                .buttonStyle(.plain).disabled(VoiceMatcher.normalise(drafts[id] ?? "").isEmpty)
                .accessibilityIdentifier("voice-nickname-add").accessibilityLabel("Add nickname")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.75)))
    }

    private func addDraft(_ tr: VoiceTraining, _ id: Int) {
        if tr.names.addNickname(drafts[id] ?? "", for: id) { drafts[id] = "" }
    }

    private func trickRow(_ t: VoiceTrick, _ tr: VoiceTraining) -> some View {
        let word = tr.word(for: t) ?? t.suggestion
        let stars = ShowTrickInfo.difficulty(t)
        let scope = voice.care.flatMap { c in c.jelly(voice.subjectID).flatMap { c.store.trickScope(t, character: $0.character) } }
        let who = tr.names.displayName(voice.subjectID)
        return Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
            voice.show(t)          // he does it now
            close()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: Self.symbol(t)).font(.system(size: 18, weight: .semibold)).foregroundStyle(FocusStyle.brown)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(t.title).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(FocusStyle.brown)
                    HStack(spacing: 8) {
                        if t != .come {
                            HStack(spacing: 2) {
                                ForEach(0..<3, id: \.self) { k in Image(systemName: k < stars ? "star.fill" : "star").font(.system(size: 10, weight: .black)).foregroundStyle(k < stars ? ShowUI.goldDeep : FocusStyle.brown.opacity(0.25)) }
                            }
                        }
                        if let scope { Text(scope == .everyone ? "Everyone" : "\(who)'s own").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(FocusStyle.brown.opacity(0.8)) }
                    }
                }
                Spacer()
                Text("\u{201C}\(word)\u{201D}")
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(FocusStyle.brown)
                    .padding(.horizontal, 9).padding(.vertical, 2)
                    .background(Capsule().fill(FocusStyle.brown.opacity(0.12)))
            }
            .padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.75)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("voice-trick-\(t.rawValue)")
        .accessibilityLabel("\(t.title). Say \(word).\(scope.map { $0 == .everyone ? " A trick for everyone." : " \(who)'s own trick." } ?? "")")
        .accessibilityHint("\(who) does it now.")
    }
}

/// The mic's input and accessibility (hold, or tap-to-talk; VoiceOver / Switch Control activate; Space on a keyboard).
private struct MicInput: ViewModifier {
    let voice: VoiceCoordinator
    var openBook: () -> Void
    let slashed: Bool
    let listening: Bool
    @Binding var down: Bool

    private var gesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !down else { return }
                down = true
                if VoiceCoordinator.tapMode {                            // tap-to-talk: a tap starts, the next tap stops
                    if !slashed { voice.toggleListening() }
                } else if !slashed { voice.begin() }                     // begin() warms the mic first thing
            }
            .onEnded { _ in
                down = false
                if slashed { voice.slashedTap() } else if !VoiceCoordinator.tapMode { voice.release() }          // slashed: retry + say why (VoiceNoticeSheet)
            }
    }

    private func toggle() { if slashed { voice.slashedTap() } else { voice.toggleListening() } }

    func body(content: Content) -> some View {
        content
            .gesture(gesture)
            .background {
                Button("") { toggle() }.keyboardShortcut(.space, modifiers: []).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)          // hardware keyboard
            }
            .accessibilityElement()
            .accessibilityIdentifier("voice-mic")
            .accessibilityLabel(VoiceMicButton.micLabel(slashed: slashed, name: voice.subjectName))
            .accessibilityValue(listening ? "listening" : "ready")
            .accessibilityHint(VoiceMicButton.micHint(slashed: slashed))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }                             // VoiceOver / Switch Control: a tap toggles (no hold needed)
            .accessibilityAction(named: "Open trick book") { openBook() }
            .accessibilityShowsLargeContentViewer { Label("Talk", systemImage: slashed ? "mic.slash.fill" : "mic.fill") }
    }
}
