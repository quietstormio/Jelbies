//
//  OpeningStory.swift
//  The game opening: a ~30 s animated story that plays on a NEW game (title screen -> this -> the species picker) and from Settings > "Watch the
//  opening" (which replays it and returns to the room; no picker, no save changes). Seven beats on one camera (OpeningArt.swift):
//    1 night sky, drifting down through clouds   2 the clouds part on Jelly Isle, dawn   3 push in to the Jelly Spring, dewdrops fall
//    (the four coloured drops shimmer at the end of beat 3)   4 each drop pops into its real 3D Jelbie (ShowcaseStage cutout)
//    6 they turn to the player, blink and hop   7 "Which one will you take home?" and a cross-fade into the picker's blue page.
//  A tap anywhere moves on; "Skip" (top right) always leaves. Reduce Motion: no camera travel, no drifting, plain fades. VoiceOver reads each
//  caption. Audio: Resources/opening_underscore (piano + strings) and opening_twinkle / dew_chime / pop plus the app's sparkles.
//  Simulator-only capture flag: -OpeningBeat 1...7 starts at that beat (and holds it: no auto-advance) for screenshots.
//

import SwiftUI

enum OpeningScript {
    /// Each caption is split into word groups that fade in one after the other. Joined with spaces they are the exact story text.
    static let captions: [[String]] = [
        ["High above", "the clouds…"],
        ["…floats a little town", "called Jelly Isle.", "You've just moved in!"],
        ["In the middle of town", "is the Jelly Spring.", "Every morning, a few", "of its dewdrops jiggle awake…"],
        ["…as Jelmiko!"],
        ["Every Jelmiko needs", "someone to take care", "of them."],
        ["Look after them,", "and they'll grow:", "learning tricks,", "making friends,", "and competing around town", "in races, shows and more."],
        ["The Spring has a welcome gift", "for its newest neighbour.", "Which one will you take home?"],
    ]
    /// Seconds each beat lasts on its own.
    static let durations: [Double] = [5.2, 6.6, 8.2, 4.6, 4.8, 7.4, 6.0]
    /// The Jelbies, in the picker's order (blue, yellow, purple, green): character ids.
    static let characters = [0, 1, 3, 2]
    static let names = ["Blue", "Lemon Drop", "Taro", "Matcha"]
    /// Earliest local time (s into beat 4) each drop may pop: 0.7 s apart. A drop pops only when its Jelbie is ready too, and never before the one before it (`pump`).
    static let popTimes: [Double] = [0.4, 1.1, 1.8, 2.5]
    /// Beat 4 waits this long for the Jelbies at most (a stage that never comes cannot hang the story; its drop then pops the moment its Jelbie is ready, in order).
    static let beatCap = 12.0
    /// After the last pop (spaced 0.7 s apart): the pause before the next beat, and after a tap's quick pops.
    static let afterLastPop = 1.2, afterQuickPop = 0.5
    /// Seconds between pops: the normal rhythm, leftovers after the beat, and a tap's quick pops.
    static let popGap = 0.7, lateGap = 0.3, quickGap = 0.15
    /// The first Jelbie stage is mounted this long after the story starts (the first build is the heavy one; the opening fade and the music start first).
    static let mountDelay = 1.5
    static func full(_ beat: Int) -> String { captions[beat].joined(separator: " ") }
}

@MainActor @Observable final class OpeningState {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    var beat = 0
    var beatStart = Date()
    var beatEnd = Date().addingTimeInterval(5)
    var storyStart = Date()
    var camFrom = OpeningCam()
    var camTo = OpeningCam()
    var camT0 = Date()
    var camDur = 1.0
    var dropStart: Date?
    var popAt: [Date?] = [nil, nil, nil, nil]
    var appearAt: [Date?] = [nil, nil, nil, nil]
    var mounted = [false, false, false, false]
    var models: [MelonModel?] = [nil, nil, nil, nil]
    var mountStarted = false
    var lastPopAt: Date?
    var quick = false                     // a tap in beat 4 or later: the pops that are left come fast
    var pumpTask: Task<Void, Never>?
    var leaving = false
    var sceneOpacity = 1.0
    var token = 0
    var beatTask: Task<Void, Never>?
    var stageTask: Task<Void, Never>?
    var soundCaption: (text: String, at: Date)?
    var snapshot: [String: Any] = [:]
    var viewSize: CGSize = .zero          // the story view's own size (window, not display)
}

struct OpeningStoryView: View {
    @State private var st = OpeningState()
    let replay: Bool
    var finished: () -> Void

    @State private var cameraRig = PickerCamera()          // the same close-up framing the species picker uses (PhotoCam, process-wide)
    @Environment(\.accessibilityReduceMotion) private var reduceMotionEnv
    @Environment(\.scenePhase) private var scenePhase

    private var motion: Bool { !(reduceMotionEnv || A11ySettings.shared.reduceMotion) }
    private var holdBeat: Int? {
        #if targetEnvironment(simulator)
        let d = UserDefaults.standard
        return d.object(forKey: "OpeningBeat") != nil ? min(max(d.integer(forKey: "OpeningBeat"), 1), 7) - 1 : nil
        #else
        return nil
        #endif
    }
    /// Simulator capture flags: `-OpeningRun n` plays the story (no hold) from beat n; `-OpeningSkipAt s` presses Skip s seconds in.
    private var runFrom: Int {
        #if targetEnvironment(simulator)
        let d = UserDefaults.standard
        return d.object(forKey: "OpeningRun") != nil ? min(max(d.integer(forKey: "OpeningRun"), 1), 7) - 1 : 0
        #else
        return 0
        #endif
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                OArt.mix(0x070A2B, 0x7DB0EC, 0).ignoresSafeArea()
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                    frame(now: tl.date, size: size)
                }
                Color.clear.contentShape(Rectangle()).onTapGesture { tapped() }.accessibilityHidden(true)
                skipPill(geo)
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .opacity(st.leaving && replay ? 0 : 1)          // (a new game's story is faded by the phase change itself, over the picker built beneath it)
        .animation(.easeOut(duration: 0.4), value: st.leaving)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { new in
            let changed = st.viewSize != .zero && st.viewSize != new
            st.viewSize = new
            if changed {
                if HUDLayout.isPad {
                    // iPad window resized / rotated mid-story: glide from where the camera is now to the new size's framing for this beat (no snap), over what is left
                    // of the beat's push.
                    let now = Date()
                    let left = max(st.camDur - now.timeIntervalSince(st.camT0), 0.01)
                    st.camFrom = camera(at: now); st.camTo = target(st.beat, size: new)
                    st.camT0 = now; st.camDur = !motion ? 0.01 : max(left, 0.6)
                } else {
                    // iPhone: original behaviour, snap to the new size's framing at once.
                    let t = target(st.beat, size: new); st.camFrom = t; st.camTo = t; st.camT0 = Date()
                }
            }
        }
        .task { begin() }
        .onDisappear { teardown() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { AudioHub.shared.resumeOpeningMusic() } }          // back from the background: the story's music plays on
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("opening-story")
    }

    // MARK: one frame

    private func frame(now: Date, size: CGSize) -> some View {
        let cam = camera(at: now)
        let pr = OpeningProjector(size: size, cam: cam)
        let local = now.timeIntervalSince(st.beatStart)
        var d = OpeningDraw()
        d.motion = motion
        d.t = motion ? now.timeIntervalSince(st.storyStart) : 0
        d.dropT = st.dropStart.map { motion ? now.timeIntervalSince($0) : 9 }
        d.home = st.beat == 1 ? OArt.smooth(local / 1.6) : (st.beat == 2 ? OArt.smooth(1 - local / 1.0) : 0)
        let waiting = st.beat >= 3 && st.popAt.contains { $0 == nil }
        d.shiver = st.beat == 2 ? OArt.smooth((local - 4.6) / 1.2) : (st.beat == 3 ? max(waiting ? 0.15 : 0, 1 - local / 0.5) : (waiting ? 0.15 : 0))          // the four drops shimmer just before they wake (and a little while one waits for its Jelbie)
        for k in 0..<4 {
            d.gone[k] = st.popAt[k] != nil
            if st.beat >= 3, st.popAt[k] == nil {
                // swells to a gentle breathing (never full, so a drop that waits for its Jelbie neither bursts nor freezes)
                let ramp = st.beat > 3 ? 1 : OArt.smooth(1 - (OpeningScript.popTimes[k] - local) / 0.45)
                let breath = motion ? 0.5 + 0.5 * sin(now.timeIntervalSince(st.storyStart) * 7 + Double(k) * 1.7) : 0.5
                d.swell[k] = ramp * (0.42 + 0.2 * breath)
            }
        }
        let bob = d.bob
        return ZStack {
            Canvas { ctx, _ in OArt.scene(ctx, pr, d) }
                .opacity(st.sceneOpacity)
            if cam.hand > 0.001 {
                PickerBackdrop(top: SpeciesLook.of(0).top, bottom: SpeciesLook.of(0).bottom, calm: !motion, rayOriginY: size.height > size.width ? 0.38 : 0.45)
                    .opacity(cam.hand)
            }
            scrim(size)
            Canvas { ctx, _ in shadows(ctx, pr, now: now, bob: bob) }
            jelbies(now: now, pr: pr, bob: bob)
            Canvas { ctx, _ in bursts(ctx, pr, now: now, local: local, bob: bob) }
            overlayTexts(now: now, local: local, size: size, pr: pr)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    private func scrim(_ size: CGSize) -> some View {
        LinearGradient(colors: [Color(hex: 0x2A2060).opacity(0), Color(hex: 0x2A2060).opacity(0.42)], startPoint: .top, endPoint: .bottom)
            .frame(height: size.height * 0.42)
            .frame(maxHeight: .infinity, alignment: .bottom)
    }

    // MARK: the camera

    private func camera(at now: Date) -> OpeningCam {
        let u = min(max(now.timeIntervalSince(st.camT0) / max(st.camDur, 0.01), 0), 1)
        let e = u * u * u * (u * (u * 6 - 15) + 10)          // smootherstep
        return OpeningCam.mix(st.camFrom, st.camTo, e)
    }

    private func target(_ b: Int, size: CGSize) -> OpeningCam {
        let land = size.width > size.height
        switch b {
        case 0: return OpeningCam(cy: 500, zoom: 1, warm: 0.03, part: 0, hand: 0)
        case 1: return OpeningCam(cy: 818, zoom: 1, warm: 1, part: 1, hand: 0)
        case 2: return OpeningCam(cy: 790, zoom: land ? 2.1 : 2.3, warm: 1, part: 1, hand: 0)
        case 3: return OpeningCam(cy: 800, zoom: land ? 2.15 : 1.75, warm: 1, part: 1, hand: 0)
        case 4, 5: return OpeningCam(cy: 800, zoom: land ? 2.2 : 1.8, warm: 1, part: 1, hand: 0)
        default: return OpeningCam(cy: 800, zoom: land ? 2.2 : 1.8, warm: 1, part: 1, hand: 1)
        }
    }

    // MARK: 3D Jelbies

    private func restPoint(_ k: Int, _ pr: OpeningProjector, bob: Double) -> CGPoint {
        pr.island(200 + (Double(k) - 1.5) * 58, 140 + (k == 1 || k == 2 ? -4 : 4), bob: bob)
    }
    private func orbPoint(_ k: Int, _ pr: OpeningProjector, bob: Double) -> CGPoint {
        pr.island(OArt.orbX[k], OArt.orbY[k] - 10, bob: bob)
    }

    private func jelbies(now: Date, pr: OpeningProjector, bob: Double) -> some View {
        let f = 58 * pr.zs * 1.5                  // the frame is ~1.5 x the spacing between them (the picker's close-up framing fills it)
        return ZStack {
            ForEach(0..<4, id: \.self) { k in
                if st.mounted[k] {
                    let st = pose(k, now: now, pr: pr, bob: bob, f: f)
                    ShowcaseStage(roster: [OpeningScript.characters[k]], focusFirst: true, fullScreen: false, cutout: true, onReady: { m in ready(k, m) }, silent: true, plantedWave: AdoptionCenter.springPlantedWave)
                        .frame(width: f, height: f)
                        .scaleEffect(st.scale, anchor: .init(x: 0.5, y: 0.73))
                        .position(x: st.feet.x, y: st.feet.y - 0.23 * f)
                        .opacity(st.opacity)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where the k-th Jelbie is: hidden in its drop, then leaping out of it to its spot on the grass.
    private func pose(_ k: Int, now: Date, pr: OpeningProjector, bob: Double, f: Double) -> (feet: CGPoint, scale: Double, opacity: Double) {
        guard let a = st.appearAt[k] else { return (restPoint(k, pr, bob: bob), 0.01, 0) }
        let rest = restPoint(k, pr, bob: bob)
        let age = now.timeIntervalSince(a)
        guard motion else { return (rest, 1, OArt.smooth(age / 0.5)) }
        let dur = 0.62
        let p = min(max(age / dur, 0), 1)
        let from = orbPoint(k, pr, bob: bob)
        let e = 1 - pow(1 - p, 2.2)
        let arc = -sin(p * .pi) * 0.9 * (pr.zs * 62)
        let feet = CGPoint(x: from.x + (rest.x - from.x) * e, y: from.y + (rest.y - from.y) * e + arc)
        // a squishy pop: from a speck, overshoot, settle
        let u = min(age / 0.5, 1)
        let c1 = 1.70158, c3 = c1 + 1
        let back = 1 + c3 * pow(u - 1, 3) + c1 * pow(u - 1, 2)
        let land = age > dur ? max(0, 1 - (age - dur) / 0.5) : 0
        let squash = 1 - 0.07 * sin(land * .pi * 3) * land
        return (feet, max(0.05, 0.12 + 0.88 * back) * squash, min(1, age / 0.1))
    }

    /// Jelbie k stands on its spot in its (invisible) stage. Its drop pops when its turn comes (`pump`): a drop never bursts without it, and it never leaps out of nothing.
    private func ready(_ k: Int, _ m: MelonModel) {
        st.models[k] = m
        m.care.brainFor(0)?.voiceMuted = true          // (a drop that has not burst makes no sound)
        pump()
    }

    private func appear(_ k: Int) {
        st.appearAt[k] = Date()
        guard motion else { perform(k, [.blink]); return }
        let t = st.token
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 760_000_000)
            guard !Task.isCancelled, st.token == t else { return }
            switch k {
            case 0: perform(k, [.idle(.look)])
            case 1: perform(k, [.idle(.tail)])
            case 2: perform(k, [.hop, .idle(.stretch)])
            default: perform(k, [.idle(.flapHop)])
            }
        }
    }

    /// Asks the Jelbie for the first of these moves it is free to take (the same rules as the picker's).
    private func perform(_ k: Int, _ moves: [StageMove]) {
        guard let m = st.models[k], !m.paused, let b = m.care.brainFor(0) else { return }
        for move in moves {
            switch move {
            case .blink: b.blinkRequested = true
            case .face(let f): b.face(f, hold: 2.2)
            case .hop: b.wantJoy()
            case .idle(let kind):
                guard b.commandedIdle == nil, b.idleState.kind == nil, case .none = b.script else { continue }
                if kind == .flapHop, b.feature != .wings || b.wingsFolded { b.wantJoy(); return }
                b.commandedIdle = kind
                return
            }
        }
    }

    // MARK: shadows, sparkles

    private func shadows(_ ctx: GraphicsContext, _ pr: OpeningProjector, now: Date, bob: Double) {
        for k in 0..<4 {
            guard let a = st.appearAt[k] else { continue }
            let age = now.timeIntervalSince(a)
            let u = motion ? OArt.smooth((age - 0.35) / 0.35) : OArt.smooth(age / 0.5)
            let p = restPoint(k, pr, bob: bob)
            let r = 17 * pr.zs
            ctx.fill(OArt.ell(p.x, p.y + 1, r * 1.9, r * 0.62), with: .radialGradient(Gradient(colors: [OArt.C(0xFFFFFF, 0.35 * pr.cam.hand * u), OArt.C(0xFFFFFF, 0)]), center: CGPoint(x: p.x, y: p.y), startRadius: 0, endRadius: r * 1.9))
            ctx.fill(OArt.ell(p.x, p.y + 1, r * 0.95, r * 0.28), with: .color(Color(hex: 0x2E4A2E).opacity(0.22 * u)))
        }
    }

    private func bursts(_ ctx: GraphicsContext, _ pr: OpeningProjector, now: Date, local: Double, bob: Double) {
        let u = pr.zs
        for k in 0..<4 {
            guard let pa = st.popAt[k] else { continue }
            let col = OArt.orbColors[k]
            let age = now.timeIntervalSince(pa)
            if age >= 0, age < 1.1 {
                let c = orbPoint(k, pr, bob: bob)
                let g = age / 1.1
                ctx.stroke(OArt.ell(c.x, c.y, 8 * u + g * 46 * u, 8 * u + g * 46 * u), with: .color(OArt.C(0xFFFFFF, 0.85 * (1 - g))), lineWidth: 3 * (1 - g) + 0.5)
                ctx.fill(OArt.ell(c.x, c.y, 30 * u * (1 - g), 30 * u * (1 - g)), with: .radialGradient(Gradient(colors: [OArt.C(0xFFFFFF, 0.9 * (1 - g)), OArt.C(col, 0)]), center: c, startRadius: 0, endRadius: 30 * u * (1 - g) + 1))
                for i in 0..<14 {
                    let a = Double(i) / 14 * .pi * 2 + Double(k) * 0.7
                    let sp = 0.6 + OArt.hash(i, 60 + k) * 0.8
                    let d = (14 + 62 * sp * (1 - pow(1 - g, 2))) * u
                    let pt = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d + g * g * 18 * u)
                    let r = (2.0 + OArt.hash(i, 70) * 2.4) * (1 - g * 0.7) * max(0.8, u)
                    ctx.fill(i % 3 == 0 ? OArt.star4(pt, r * 2.2) : OArt.ell(pt.x, pt.y, r, r), with: .color(i % 2 == 0 ? OArt.C(0xFFFFFF, 1 - g) : OArt.C(col, 1 - g)))
                }
            }
            // a second small sparkle where it lands
            if let a = st.appearAt[k], motion {
                let la = now.timeIntervalSince(a) - 0.6
                if la > 0, la < 0.8 {
                    let c = restPoint(k, pr, bob: bob)
                    let g = la / 0.8
                    for i in 0..<8 {
                        let an = Double(i) / 8 * .pi * 2
                        let d = (10 + 30 * g) * u
                        ctx.fill(OArt.star4(CGPoint(x: c.x + cos(an) * d, y: c.y - 6 * u + sin(an) * d * 0.5), (2.6 * (1 - g) + 0.5) * max(1, u)), with: .color(OArt.C(i % 2 == 0 ? 0xFFFFFF : col, 1 - g)))
                    }
                }
            }
        }
        // beats 6 and 7: little twinkles over the Jelbies' heads
        if st.beat >= 4, motion {
            let t = now.timeIntervalSince(st.storyStart)
            for k in 0..<4 {
                let base = restPoint(k, pr, bob: bob)
                for j in 0..<3 {
                    let ph = (t * 0.6 + Double(k) * 0.37 + Double(j) / 3).truncatingRemainder(dividingBy: 1)
                    let pt = CGPoint(x: base.x + (Double(j) - 1) * 24 * u + sin(t + Double(k)) * 4, y: base.y - (62 + 38 * ph) * u)
                    let a = sin(ph * .pi)
                    ctx.fill(OArt.star4(pt, (2 + 3.6 * a) * max(1, u * 0.8)), with: .color(OArt.C(0xFFFFFF, 0.9 * a)))
                }
            }
        }
    }

    // MARK: text

    @ViewBuilder
    private func overlayTexts(now: Date, local: Double, size: CGSize, pr: OpeningProjector) -> some View {
        let portrait = size.height >= size.width
        ZStack {
            captionView(now: now, local: local, size: size, portrait: portrait)
            if st.beat == 5 { careIcons(now: now, local: local, size: size, portrait: portrait) }
            if A11ySettings.shared.captions, let sc = st.soundCaption, now.timeIntervalSince(sc.at) < 2.2 {
                Text(sc.text).font(SK.font(15, .semibold)).foregroundStyle(SK.ink)
                    .padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(Color.white.opacity(0.85)))
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, size.height * 0.1)
            }
        }
    }

    /// The caption's font size: the phone's caps (34 upright / 32 sideways) times the card scale on iPad (1 on a phone), then the long-caption factor.
    static func captionSize(size: CGSize, portrait: Bool, long: Bool) -> CGFloat {
        let k = HUDLayout.padCardScale(size: size)
        return (portrait ? min(34 * k, size.width * 0.087) : min(32 * k, size.height * 0.085)) * (long ? 0.86 : 1)
    }

    private func captionView(now: Date, local: Double, size: CGSize, portrait: Bool) -> some View {
        let groups = OpeningScript.captions[st.beat]
        let longK: CGFloat = OpeningScript.full(st.beat).count > 55 ? 0.86 : 1          // the long captions get a little smaller
        let fontSize = Self.captionSize(size: size, portrait: portrait, long: longK < 1)
        let out = st.beatEnd.timeIntervalSince(now)
        let gap = groups.count > 4 ? 0.6 : 0.95
        let outFade = holdBeat != nil ? 1 : OArt.smooth(out / 0.5)
        let pieces: [Text] = groups.enumerated().map { i, g in
            let a = motion ? OArt.smooth((local - 0.35 - Double(i) * gap) / 0.7) : (local > 0.2 + Double(i) * 0.5 ? 1 : 0)
            return Text(g).foregroundStyle(Color.white.opacity(a))
        }
        let joined = pieces.dropFirst().reduce(pieces[0]) { Text("\($0) \($1)") }
        return joined
            .font(SK.font(fontSize, .heavy))
            .multilineTextAlignment(.center)
            .lineSpacing(fontSize * 0.1)
            .shadow(color: Color(hex: 0x2A2060).opacity(0.65), radius: 7, y: 2)
            .shadow(color: Color(hex: 0x2A2060).opacity(0.35), radius: 1, y: 1)
            .padding(.horizontal, size.width * (portrait ? 0.08 : 0.16))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, size.height * (portrait ? (st.beat == 5 ? 0.175 : 0.10) : (st.beat == 5 ? 0.17 : 0.075)))
            .opacity(outFade)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(OpeningScript.full(st.beat))
            .accessibilityAddTraits(.isHeader)
            .id(st.beat)
    }

    /// Beat 6: three tiny badges pop in under the caption: a checkered flag (races), a star with ribbons (shows) and a volleyball.
    private func careIcons(now: Date, local: Double, size: CGSize, portrait: Bool) -> some View {
        let d: CGFloat = portrait ? 54 : 46
        return Canvas { ctx, sz in
            let y = sz.height * (portrait ? 0.935 : 0.915)
            for i in 0..<3 {
                let t0 = 3.4 + Double(i) * 0.55
                let age = local - t0
                guard age > 0 else { continue }
                let u = st.leaving ? 1 : min(age / 0.45, 1)
                let c1 = 1.70158, c3 = c1 + 1
                let k = motion ? max(0.05, 1 + c3 * pow(u - 1, 3) + c1 * pow(u - 1, 2)) : 1
                let cx = sz.width / 2 + (Double(i) - 1) * Double(d) * 1.9
                var c = ctx
                c.translateBy(x: cx, y: y); c.scaleBy(x: k, y: k); c.opacity = min(1, age / 0.15)
                OpeningIcons.badge(c, i, d: Double(d))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func skipPill(_ geo: GeometryProxy) -> some View {
        Button { skip() } label: {
            HStack(spacing: 5) {
                Text("Skip").font(SK.font(17, .heavy))
                Image(systemName: "forward.fill").font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(SK.ink)
            .padding(.horizontal, 16).frame(minWidth: 72, minHeight: 44)
            .background(Capsule().fill(Color.white.opacity(0.78)).shadow(color: Color(hex: 0x2A2060).opacity(0.25), radius: 6, y: 2))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.2))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Skip the opening")
        .accessibilityIdentifier("opening-skip")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.top, max(geo.safeAreaInsets.top, Self.windowInsets.top, 14) + 6).padding(.trailing, max(geo.safeAreaInsets.trailing, Self.windowInsets.right, 0) + 16)
    }

    private static var windowInsets: UIEdgeInsets {
        (UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow })?.safeAreaInsets ?? .zero
    }

    // MARK: flow

    private var storySize: CGSize { st.viewSize == .zero ? (UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.coordinateSpace.bounds.size ?? .zero) : st.viewSize }

    private func begin() {
        if replay { st.snapshot = Self.saveSnapshot(); AudioHub.shared.earsDancing(true) }
        st.storyStart = Date()
        let size = storySize
        let first = holdBeat ?? runFrom
        FrameLog.startIfWanted()
        if !replay { PickerWarm.shared.reset() }
        #if targetEnvironment(simulator)
        if UserDefaults.standard.object(forKey: "OpeningSkipAt") != nil {
            let s = UserDefaults.standard.double(forKey: "OpeningSkipAt")
            Task { @MainActor in try? await Task.sleep(nanoseconds: UInt64(s * 1e9)); skip() }
        }
        #endif
        Task { @MainActor in for _ in 0..<6 { LaunchGate.shared.stageTicked(); try? await Task.sleep(nanoseconds: 800_000_000) } }          // a cold launch straight into the story: let the curtain go
        st.camFrom = first == 0 ? OpeningCam() : target(first - 1, size: size)
        AudioHub.shared.playOpening("opening_underscore", volume: 0.85, music: true, fadeIn: 1.5)
        enter(first, tapped: false, initial: true)
        mountStages()
        startPump()
    }

    private func enter(_ b: Int, tapped: Bool, initial: Bool = false) {
        st.beatTask?.cancel()
        st.token += 1
        let now = Date()
        FrameLog.mark("beat \(b + 1)")
        let size = storySize
        st.camFrom = initial && b == 0 ? OpeningCam() : camera(at: now)
        st.camTo = target(b, size: size)
        st.camT0 = now
        // (beat 4's pull-out is quick: the first Jelbie lands ~1 s in, far left, and must land inside the picture, not half off the edge)
        st.camDur = !motion ? 0.01 : (initial && b > 0 ? 0.01 : (tapped ? 1.3 : [6.2, 6.0, 3.4, 1.3, 3.0, 3.5, 3.6][b]))
        if initial && b > 0 { st.camFrom = st.camTo }
        st.beat = b
        st.beatStart = now
        let vo = UIAccessibility.isVoiceOverRunning ? 1.7 : 1
        let dur = OpeningScript.durations[b] * vo
        st.beatEnd = now.addingTimeInterval(b == 3 ? OpeningScript.beatCap * vo : dur)          // (beat 4 ends by itself: after the last pop, or at the cap; see `pump`)
        if !motion && !initial { st.sceneOpacity = 0; withAnimation(.easeInOut(duration: 0.6)) { st.sceneOpacity = 1 } }
        if b >= 2 && st.dropStart == nil { st.dropStart = now.addingTimeInterval(initial && holdBeat != nil && b >= 3 ? -5 : 0) }
        A11yAnnounce.say(OpeningScript.full(b), priority: .high)
        schedule(b, token: st.token)
        if holdBeat == nil, b != 3 { startTimer(after: dur) }
        pump()
    }

    private func startTimer(after s: Double) {
        st.beatTask?.cancel()
        let b = st.beat
        st.beatEnd = Date().addingTimeInterval(s)
        st.beatTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
            guard !Task.isCancelled, st.beat == b else { return }
            advance(tapped: false)
        }
    }

    private func advance(tapped: Bool) {
        if st.beat >= 6 { finish(); return }
        enter(st.beat + 1, tapped: tapped)
    }

    private func tapped() {
        guard !st.leaving else { return }
        if holdBeat != nil { return }
        if st.beat >= 3 { st.quick = true }
        if st.beat == 3 {
            // the Jelbies that are ready pop at once, in order (0.15 s apart); the story moves on when the last one has (or at the cap, at most a few seconds from now)
            st.beatEnd = min(st.beatEnd, Date().addingTimeInterval(4))
            if st.popAt.allSatisfy({ $0 != nil }) { advance(tapped: true) } else { pump() }
            return
        }
        advance(tapped: true)
    }

    private func skip() {
        guard !st.leaving else { return }
        finish()
    }

    private func finish() {
        guard !st.leaving else { return }
        FrameLog.mark("opening-finish beatEndIn=\(st.beatEnd.timeIntervalSinceNow)")
        st.leaving = true
        st.beatTask?.cancel(); st.stageTask?.cancel(); st.pumpTask?.cancel()
        st.token += 1
        if replay {
            AudioHub.shared.stopOpening(fade: 1.6)          // >= 1.5 s: the room theme fades in over 3 s underneath (AudioHub.start)
            cameraRig.release()          // before the room engages its own
            AudioHub.shared.earsDancing(false); Self.restoreSnapshot(st.snapshot); st.snapshot = [:]          // before the room reads its save again
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 120_000_000)
                finished()
            }
            return
        }
        // A new game: the first picker is built under the story (ContentView, PickerWarm). The story holds until its Jelmiko stands (3 s at most) and the story's blue page is
        // fully in (a Skip before beat 7 glides to it), then the story itself fades away over the finished picker. The camera stays engaged: the picker owns it from here.
        let now = Date()
        PickerWarm.shared.requested = true
        if st.beat < 6 {
            st.camFrom = camera(at: now); st.camTo = target(6, size: storySize); st.camT0 = now; st.camDur = motion ? 0.9 : 0.01
            st.beatEnd = now.addingTimeInterval(0.4)          // the caption fades out
        }
        Task { @MainActor in
            for _ in 0..<60 where !(PickerWarm.shared.ready && camera(at: Date()).hand > 0.99) { try? await Task.sleep(nanoseconds: 50_000_000) }
            AudioHub.shared.stopOpening(fade: 1.6)
            PickerWarm.shared.revealedAt = Date()          // the fade over the picker starts: its Jelmiko may greet at half of it
            finished()
        }
    }

    private func teardown() {
        st.beatTask?.cancel(); st.stageTask?.cancel(); st.pumpTask?.cancel()
        st.token += 1
        AudioHub.shared.stopOpening(fade: 1.0)
        if replay { AudioHub.shared.earsDancing(false); Self.restoreSnapshot(st.snapshot); st.snapshot = [:] }
    }

    // MARK: audio cues and stage moves per st.beat

    private func sfx(_ name: String, _ caption: String, _ volume: Float, after: Double = 0) {
        st.soundCaption = (caption, Date())
        if after <= 0 { AudioHub.shared.playOpening(name, volume: volume) }
        else { Task { @MainActor in try? await Task.sleep(nanoseconds: UInt64(after * 1e9)); AudioHub.shared.playOpening(name, volume: volume) } }
    }

    private func cue(_ delay: Double, _ t: Int, _ action: @escaping () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, st.token == t else { return }
            action()
        }
    }

    private func schedule(_ b: Int, token t: Int) {
        switch b {
        case 0:
            cue(0.5, t) { sfx("opening_twinkle", "Twinkling stars", 0.8) }
            cue(2.9, t) { sfx("opening_twinkle", "Twinkling stars", 0.5) }
        case 1:
            cue(0.8, t) { sfx("sparkle_2", "A soft sparkle", 0.5) }
        case 2:
            for (i, tm) in OArt.orbLand.enumerated() { cue(tm + 0.05, t) { sfx("opening_dew_chime", "A dew chime", 0.5 + 0.1 * Float(i)) } }
            cue(4.8, t) { sfx("opening_twinkle", "A tingly shimmer", 0.55) }
        case 3:
            break          // the pops are not on a clock: `pump` pops each drop when its Jelbie is ready
        case 4:
            for k in 0..<4 {
                cue(0.4 + Double(k) * 0.3, t) {
                    perform(k, [.blink])
                    cue(0.3, t) { perform(k, [.hop]); perform(k, [.face(.happy)]) }
                }
            }
            cue(0.3, t) { sfx("sparkle_1", "A sparkle", 0.6) }
        case 5:
            if !replay { cue(1.2, t) { PickerWarm.shared.requested = true } }          // the first picker starts building under the story (its 3D stage, ready long before beat 7 ends)
            for i in 0..<3 { cue(3.4 + Double(i) * 0.55, t) { sfx("opening_pop", "A tiny pop", 0.45) } }
        default:
            cue(0.5, t) { sfx("perk_sparkle_1", "A sparkle", 0.55) }
        }
    }

    /// Runs ~20 times a second from the start of the story (and straight from `ready` and a tap). From beat 4 on it pops the drops: the next unpopped one, only when
    /// its Jelbie is ready, its popTime has come (beat 4, unless a tap made it quick) and the gap since the last pop has passed. So a drop never bursts without its
    /// Jelbie leaping out of it, and they come out in order, evenly. Beat 4 ends 1.2 s after the last pop, or at the cap (a stage that is still not ready pops later,
    /// in its own beat, with its own burst and sound; the ones after it wait for it).
    private func pump() {
        guard st.beat >= 3, !st.leaving else { return }
        let now = Date()
        let local = now.timeIntervalSince(st.beatStart)
        if let k = (0..<4).first(where: { st.popAt[$0] == nil }) {
            let gap = st.quick ? OpeningScript.quickGap : (st.beat > 3 ? OpeningScript.lateGap : OpeningScript.popGap)
            let timeOK = st.beat > 3 || st.quick || local >= OpeningScript.popTimes[k]
            let gapOK = st.lastPopAt.map { now.timeIntervalSince($0) >= gap } ?? true
            if st.models[k] != nil, timeOK, gapOK { popOrb(k) }
        }
        guard st.beat == 3 else { return }
        if st.popAt.allSatisfy({ $0 != nil }), let l = st.lastPopAt {
            let hold = (st.quick ? OpeningScript.afterQuickPop : OpeningScript.afterLastPop) * (UIAccessibility.isVoiceOverRunning ? 1.7 : 1)
            st.beatEnd = min(st.beatEnd, l.addingTimeInterval(hold))
        }
        if holdBeat == nil, now.isAtOrAfter(st.beatEnd) { advance(tapped: st.quick) }
    }

    private func startPump() {
        st.pumpTask?.cancel()
        st.pumpTask = Task { @MainActor in
            while !Task.isCancelled && !st.leaving {
                pump()
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }

    /// Drop k bursts and its Jelbie leaps out of it, in the same instant. Only called with the Jelbie ready.
    private func popOrb(_ k: Int) {
        guard st.popAt[k] == nil, st.models[k] != nil else { return }
        let now = Date()
        st.popAt[k] = now
        st.models[k]?.care.brainFor(0)?.voiceMuted = false
        st.lastPopAt = now
        sfx("opening_pop", "Pop!", 1)
        sfx("sparkle_\(k % 2 + 1)", "A sparkle", 0.6, after: 0.05)
        appear(k)
    }

    /// Mounts the four Jelbie stages one after the other (each builds a real 3D room, so the next one waits until the last is standing: they are ready about a second after
    /// they go live). Starts `mountDelay` into the story, in the quiet night-sky beat, so all four are ready long before the drops fall; never during the 2D animation's busiest beats.
    private func mountStages() {
        guard !st.mountStarted else { return }
        st.mountStarted = true
        cameraRig.engage()
        let delay = holdBeat != nil ? 0 : OpeningScript.mountDelay
        st.stageTask = Task { @MainActor in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
            var count = 4
            #if targetEnvironment(simulator)
            if UserDefaults.standard.object(forKey: "OpeningMount") != nil { count = UserDefaults.standard.integer(forKey: "OpeningMount") }          // capture aid: fewer live stages (the simulator is slow)
            #endif
            for k in 0..<count {                      // one at a time
                guard !Task.isCancelled else { return }
                st.mounted[k] = true
                for _ in 0..<100 where st.models[k] == nil && !Task.isCancelled { try? await Task.sleep(nanoseconds: 100_000_000) }          // (a stage that never comes: the next one starts after 10 s)
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
    }

    // MARK: replay keeps the save as it was (the previews write their Jelbies' needs / stats while they stand on the stage)

    private static func keys() -> [String] {
        (0..<4).flatMap { c in [JellyKeys.needs(c), JellyKeys.grime(c), JellyKeys.words(c), JellyKeys.stats(c), JellyKeys.perks(c), JellyKeys.bond(c)] }
    }
    static func saveSnapshot() -> [String: Any] {
        var s: [String: Any] = [:]
        for k in keys() { if let v = UserDefaults.standard.object(forKey: k) { s[k] = v } }
        return s
    }
    static func restoreSnapshot(_ s: [String: Any]) {
        for k in keys() { if let v = s[k] { UserDefaults.standard.set(v, forKey: k) } else { UserDefaults.standard.removeObject(forKey: k) } }
    }
}
