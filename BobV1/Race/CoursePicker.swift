//
//  CoursePicker.swift
//  The Track lobby's course picker: one card per course (Puddle ... Whirlpool) with its shape, its class, a lock on the ones not yet open (and what opens them), and the prizes of the picked one.
//  Picking writes RaceFlow.courseTier through GameCare.chooseCourse.
//

import SwiftUI
import simd

/// The shape of a course as a path: the centreline and the three lanes, scaled to fit a box, start dot and finish flag.
struct CourseMiniMap: View {
    let course: RaceCourse
    var lineWidth: CGFloat = 7
    var tint: Color = Color(hex: 0xE5A88E)

    /// The centreline points mapped into `size` with a margin, keeping proportion, in the race camera's orientation: world x to the right, world z
    /// DOWN the box (the start line far away at the top, the finish near the player at the bottom), so the card's shape is the track as seen from
    /// the finish end, with a right turn bending to the right.
    static func points(_ course: RaceCourse, in size: CGSize, lane: Int = 1, margin: CGFloat = 8) -> [CGPoint] {
        let pts = course.polyline(lane: lane, step: 0.3)
        let all = course.polyline(lane: 0, step: 0.5) + course.polyline(lane: 2, step: 0.5)
        var lo = SIMD2<Float>(.infinity, .infinity), hi = -lo
        for p in all { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let w = max(hi.x - lo.x, 0.5), h = max(hi.y - lo.y, 0.5)
        let sc = min((size.width - 2 * margin) / CGFloat(w), (size.height - 2 * margin) / CGFloat(h))
        let ox = (size.width - CGFloat(w) * sc) / 2, oy = (size.height - CGFloat(h) * sc) / 2
        return pts.map { CGPoint(x: ox + CGFloat($0.x - lo.x) * sc, y: oy + CGFloat($0.y - lo.y) * sc) }
    }

    static func path(_ pts: [CGPoint]) -> Path {
        var p = Path()
        guard let f = pts.first else { return p }
        p.move(to: f)
        for q in pts.dropFirst() { p.addLine(to: q) }
        return p
    }

    var body: some View {
        GeometryReader { g in
            let pts = Self.points(course, in: g.size)
            ZStack {
                Self.path(pts).stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                Self.path(pts).stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round, dash: [3, 3]))
                if let s = pts.first { Circle().fill(SK.mint).frame(width: lineWidth + 3, height: lineWidth + 3).position(s) }
                if let f = pts.last {
                    Image(systemName: "flag.checkered").font(.system(size: 11, weight: .black)).foregroundStyle(SK.ink).position(x: f.x, y: f.y + 8)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The Track lobby's course carousel (to the lobby mockups): "Course  N of 5 open", a card per course (its shape on a green field, its class and this runner's wins),
/// and the info line with the blurb and the prizes. A tap on a locked card shows what opens it for a few seconds. Picking writes RaceFlow.courseTier through GameCare.chooseCourse.
struct CoursePicker: View {
    let care: GameCare
    /// The runner whose wins are counted on the cards (his character).
    var runner: Int
    var bleed = true
    var hint: LobbyHint
    @Environment(\.dynamicTypeSize) private var typeSize
    private var progress: CourseProgress { care.race.progress }
    private var chosen: CourseTier { care.race.courseTier }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LobbyLabelRow(title: "Course", trailing: "\(CourseTier.allCases.filter { isOpen($0) }.count) of \(CourseTier.allCases.count) open")
            LobbyCarousel(bleed: bleed, scrollTo: chosen.index >= 2 ? "course-card-\(chosen.rawValue)" : nil, padCount: CourseTier.allCases.count) {
                ForEach(CourseTier.allCases, id: \.rawValue) { t in card(t).id("course-card-\(t.rawValue)") }
            }
            LobbyPlaceInfo(text: hint.text ?? chosen.blurb, textID: "course-blurb",
                           prizes: LobbyPrize.places((1...3).map { RaceTuning.drops(place: $0, tier: chosen) }), prizeID: "track-prizes")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("course-picker")
        .onAppear { progress.bind(runner: runner, trophies: care.race.trophies) }          // (2026-11-16: the courses open per runner; the pick, the hint and GameCare.chooseCourse follow the Jelmiko shown)
        .onChange(of: runner) { _, r in progress.bind(runner: r, trophies: care.race.trophies) }
    }

    private func wins(_ t: CourseTier) -> Int { care.race.trophies.shelf(character: runner).raceRibbons(t).first ?? 0 }
    /// Open for the Jelmiko shown: his own win on the course below (2026-11-16, CourseProgress in RaceCourse.swift).
    private func isOpen(_ t: CourseTier) -> Bool { progress.unlocked(t, runner: runner, trophies: care.race.trophies) }

    private func card(_ t: CourseTier) -> some View {
        let open = isOpen(t), picked = t == chosen
        let w = wins(t)
        let sub = open ? t.className : "Win at \(t.below?.title ?? "")"
        return Button {
            if open { if care.chooseCourse(t) { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap() } }
            else { hint.show(progress.requirement(t) ?? "Win at \(t.below?.title ?? "")") }
        } label: {
            LobbyCarouselCard(name: t.title, sub: sub, selected: picked && open, locked: !open, wins: open ? w : 0) { CourseArt(tier: t) }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(open ? "\(t.title), \(sub)\(w > 0 ? ", won \(w) time\(w == 1 ? "" : "s")" : "")" : "\(t.title), locked. Win at \(t.below?.title ?? "")")
        .accessibilityHint(open ? t.blurb : (progress.requirement(t) ?? ""))
        .accessibilityValue(picked ? "picked" : "")
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("course-\(t.rawValue)")
    }
}


/// Every help line about the Jelly Race, in one place so it matches the control the race really uses: the pull (pull down anywhere, let go in the green). Every course uses it;
/// the hurdle courses (Splash, Wave, Tsunami, Whirlpool) add "the green clears each bar". Pure: tests read it.
nonisolated enum RaceHelp {
    /// The tip card body (16 words or fewer).
    static let tip = "Pull down and let go in the green to hop."
    /// The streak line under the tip card's demo (12 words or fewer; not in the card body, which the lint holds to 16). Exact rule: RacePullTuning.shot, a perfect hop's speed is x1.28 plus 0.025 per perfect in a row before it, up to 5.
    static let streak = "Perfect hops in a row make each hop faster, up to five."
    /// The lobby's one line for a course (12 words or fewer after the course's own description).
    static func blurb(_ c: CourseTier) -> String {
        switch c {
        case .puddle: return "The straight. Pull down, let go in the green."
        case .ripple: return "Two gentle curves. Keep pulling and hopping along."
        case .splash: return "S-bends, soft bumps and three low hurdles. Green clears each bar."
        case .wave: return "Tight turns, two hairpins and six hurdles. Green clears each bar."
        case .tsunami: return "Hairpins and runs of hurdles, back to back. The big one."
        case .whirlpool: return "One big loop out and back, twelve hurdles. Keep your rhythm."
        }
    }
    /// The "How to Play" rows of the race lobby.
    @MainActor static var rows: [(LobbyIcon.Kind, String, String)] { [
        (.feet, "Pull and Let Go", "Pull down anywhere, then let go in the green to hop."),
        (.bend, "Hop Again at Once", "Hop again as you land. Perfect hops in a row make each hop faster, up to five."),
        (.flag, "Clear the Bars", "On hurdle courses, let go in the green as a bar comes up."),
        (.run, "Speed and Focus", "Speed: longer steps, quicker feet. Focus: fewer look-arounds. Spend race points in Upgrade."),
        (.trophy, "Win to Open the Next Course", "Win the course below to open the next."),
    ] }
}
