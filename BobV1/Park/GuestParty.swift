//
//  GuestParty.swift
//  The welcome party (2026-11-06, "make the celebration when a friend comes over a little longer and more dramatic, everyone jumps around and makes Jelbie noises,
//  then back to normal ... maybe a group emote"). It runs AFTER the arrival's group hug (Park/GuestArrival.swift is untouched up to the hug):
//    hug      the existing group hug (about 8 s: walk in, huddle 5.8 s, break apart with hops)
//    dance    EVERYONE (the home Jelbies and the guest) in a group emote through the public start API `socialStartGroup`: the ring dance (chimes, bounces, quarter
//             turns, about 10 s) while the crew fits it (it takes three: two home + the guest); the circle dance (a ring that hops round, up to five) for a bigger house
//    finale   a few staggered happy hops in place (0.2...0.5 s apart per Jelbie), each with a voice
//    done     everybody is back to normal roaming (nothing held, no stuck state)
//  The voices (2 here + the emotes' own) go through the existing chirp / context voices, staggered per Jelbie, so the 2.2 s hush per Jelbie is never fought.
//  Only existing public brain moves are used: `socialStartGroup`, `startHopPlay` (the locked in-place hop that already passes EmoteFeetTests), `face`.
//

import Foundation
import simd

nonisolated enum PartyTuning {
    /// After the hug is over, a beat before the dance.
    static let startDelay: Float = 0.5
    /// The hug never started (a household of one, somebody busy): the dance is tried after this long anyway.
    static let noHugWait: Float = 4
    /// The longest the hug is waited for.
    static let hugMax: Float = 16
    /// The group emote start is retried this long, then the party goes straight to the finale.
    static let danceStartMax: Float = 4
    /// The newcomer's group cheer (between the hug and the dance): its start is retried this long, then the dance follows; it never runs longer than `cheerMax`.
    static let cheerStartMax: Float = 4
    static let cheerMax: Float = 14
    static let danceMax: Float = 24
    /// The finale: each Jelbie does this many happy hops in place, the first after `0.2...0.5 s` x its place (staggered), the next `hopGap` later.
    static let finaleHops = 2
    static let stagger: ClosedRange<Float> = 0.2...0.5
    static let hopGap: Float = 1.4
    static let finaleMax: Float = 9
    /// sleepover-fix-r1: after the dance everybody spins once in place (staggered) with a burst of hearts; after the finale the guest and one host PLAY (tag / chase), then back to normal.
    static let spinGap: Float = 0.25, spinMax: Float = 5
    static let playStartMax: Float = 4, playMax: Float = 14, playStop: Float = 4
    /// Voices of the party itself (seconds from its start, plus `voiceStagger` x the Jelbie's place): one in the hug, one in the dance; the finale's hop adds the third.
    static let voiceAt: [Float] = [1.5, 9.0]
    static let voiceStagger: Float = 0.45
}

@MainActor
struct GuestParty {
    enum Stage { case off, hug, cheer, dance, spin, finale, play, done }
    private(set) var stage: Stage = .off
    /// Seconds since the party began / since this stage began.
    private(set) var t: Float = 0, stageT: Float = 0
    /// The group emote that ran, who was in it (steer ids) and the hug that came first.
    private(set) var kind: SocialKind?
    private(set) var crew: [Int] = []
    private(set) var hugSeen = false
    private(set) var danceStarted = false
    /// The newcomer's welcome only (`begin(cheer: true)`): a group cheer between the hug and the dance. Off for the friend's party (it is unchanged).
    private(set) var cheerFirst = false, cheerStarted = false, cheerDone = false
    /// sleepover-fix-r1: the friend's arrival only (`begin(celebrate: true)`): the spin and the game of tag after the dance. The newcomer's welcome keeps its own shape.
    private(set) var celebrate = false
    /// Per member (by place): hops started in the finale, the next hop's time, voices made.
    private(set) var hops: [Int] = []
    private var nextHop: [Float] = []
    private var voices: [Int] = []
    /// sleepover-fix-r1: who has spun (by place), the pair that played (tag or chase) and whether the guest's play session was started.
    private(set) var spun: [Bool] = []
    private(set) var playKind: SocialKind?
    private(set) var playStarted = false
    private var playStopped = false

    var active: Bool { stage != .off && stage != .done }

    /// `at`: the stage to begin in (a guest's party starts at the hug; the newcomer's welcome has had its hug started by hand and can begin at the dance or the finale).
    mutating func begin(at start: Stage = .hug, cheer: Bool = false, celebrate: Bool = false) {
        self = GuestParty()
        stage = start
        cheerFirst = cheer
        self.celebrate = celebrate
    }
    /// Over budget: the dance is skipped (only before it started) and the finale plays.
    mutating func skipToFinale() { if (stage == .hug || stage == .cheer || stage == .dance) && !danceStarted && !(stage == .cheer && cheerStarted) { go(.finale) } }
    mutating func cancel() { stage = .off }

    /// Where a member's hop starts in the finale: each place `stagger` (0.2...0.5 s, a fixed non-uniform pattern) after the one before.
    static func hopOffset(place i: Int) -> Float {
        let r = PartyTuning.stagger
        var o: Float = 0
        for k in 0..<max(i, 0) { o += r.lowerBound + ((Float(k) + 1) * 0.618).truncatingRemainder(dividingBy: 1) * (r.upperBound - r.lowerBound) }
        return o
    }

    private mutating func go(_ s: Stage) { stage = s; stageT = 0 }

    /// One fixed step. `brains` / `sims`: the home Jelbies and the guest (any order, all of them). `voice(place, which)` makes the noise.
    mutating func step(brains: [BlobBrain], sims: [SoftBody], dt: Float, burst: (() -> Void)? = nil, voice: (Int, JellyVoice) -> Void) {
        guard active, brains.count == sims.count, !brains.isEmpty else { return }
        if spun.count != brains.count { spun = [Bool](repeating: false, count: brains.count) }
        if hops.count != brains.count { hops = [Int](repeating: 0, count: brains.count); nextHop = [Float](repeating: 0, count: brains.count); voices = [Int](repeating: 0, count: brains.count) }
        t += dt; stageT += dt

        // the party's own voices, staggered per Jelbie, through the hush (one in the hug, one in the dance)
        for i in brains.indices where voices[i] < PartyTuning.voiceAt.count && t >= PartyTuning.voiceAt[voices[i]] + Float(i) * PartyTuning.voiceStagger {
            if !brains[i].isSleeping { voice(i, voices[i] == 0 ? .happy : .babble) }
            voices[i] += 1
        }

        let anySocial = brains.contains { $0.social != nil }
        switch stage {
        case .hug:
            if brains.contains(where: { $0.social?.kind == .groupHug }) { hugSeen = true }
            let next: Stage = cheerFirst ? .cheer : .dance
            if hugSeen, !anySocial, stageT > PartyTuning.startDelay { go(next) }
            else if !hugSeen, stageT > PartyTuning.noHugWait, !anySocial { go(next) }
            else if stageT > PartyTuning.hugMax { go(next) }
        case .cheer:
            // the group cheer (three synced hops + a last hearty one), everybody in it; then the dance. Fewer than three awake (or no room): straight to the dance.
            if !cheerStarted {
                let awake = brains.indices.filter { !brains[$0].isSleeping }
                if awake.count >= 3, let s = awake.first(where: { brains[$0].socialFree }) {
                    let others = awake.filter { $0 != s }.map { brains[$0] }
                    if brains[s].socialStartGroup(.groupCheer, with: others, sims[s]) { cheerStarted = true }
                }
                if !cheerStarted, stageT > PartyTuning.cheerStartMax { go(.dance) }
            } else if !anySocial, stageT > 0.5 { cheerDone = true; go(.dance) }
            else if stageT > PartyTuning.cheerMax { go(.dance) }
        case .dance:
            if !danceStarted {
                let awake = brains.indices.filter { !brains[$0].isSleeping }
                let k: SocialKind = awake.count <= EmoteTuning.treatCrew ? .ringDance : .circleDance
                if awake.count >= 3, let s = awake.first(where: { brains[$0].socialFree }) {
                    let others = awake.filter { $0 != s }.map { brains[$0] }
                    if brains[s].socialStartGroup(k, with: others, sims[s]) {
                        danceStarted = true; kind = k
                        crew = brains[s].social?.crewIDs ?? []
                    }
                }
                if !danceStarted, stageT > PartyTuning.danceStartMax { go(celebrate ? .spin : .finale) }
            } else if !anySocial, stageT > 0.5 { go(celebrate ? .spin : .finale) }
            else if stageT > PartyTuning.danceMax { go(celebrate ? .spin : .finale) }
        case .spin:
            // everybody awake spins once on the spot, a quarter second apart, hearts rising (the existing in-place spin; nobody walks, so no bodies meet)
            if stageT < 0.05 { burst?() }
            var allDone = true
            for i in brains.indices where !spun[i] {
                let b = brains[i]
                if b.isSleeping { spun[i] = true; continue }
                allDone = false
                if stageT >= Float(i) * PartyTuning.spinGap, b.fxFree, b.social == nil, !b.commanded, !b.held {
                    b.startSpin(sim: sims[i]); b.face(.excited, hold: 1.6)
                    if i % 2 == 0 { voice(i, .happy) }
                    spun[i] = true
                }
            }
            if (allDone && brains.allSatisfy({ $0.fxFree || $0.isSleeping }) && stageT > 0.8) || stageT > PartyTuning.spinMax { go(.finale) }
        case .finale:
            var allDone = true
            for i in brains.indices {
                let b = brains[i]
                if b.isSleeping { continue }
                if hops[i] >= PartyTuning.finaleHops { continue }
                allDone = false
                if hops[i] == 0, nextHop[i] == 0 { nextHop[i] = Self.hopOffset(place: i) + 0.2 }
                if stageT >= nextHop[i], b.fxFree, b.social == nil, !b.commanded, !b.held {
                    b.startHopPlay(sim: sims[i], distance: 0.0001)
                    b.face(.joyArc, hold: 1.2)
                    if hops[i] == 0 { voice(i, i % 2 == 0 ? .yay : .wheee) }
                    hops[i] += 1
                    nextHop[i] = stageT + PartyTuning.hopGap + Self.hopOffset(place: i) * 0.3
                }
            }
            if (allDone && brains.allSatisfy({ $0.fxFree || $0.isSleeping }) && stageT > 0.8) || stageT > PartyTuning.finaleMax { if celebrate { go(.play); burst?() } else { go(.done) } }
        case .play:
            // the guest (the last of the cast) and one awake host play tag, or chase, for a bit; whatever the pair is doing ends at `playMax`
            guard let g = brains.indices.last, !brains[g].isSleeping else { go(.done); return }
            if !playStarted {
                let hosts = brains.indices.dropLast().filter { !brains[$0].isSleeping && brains[$0].socialFree }
                let host = hosts.min { simd_distance(brains[$0].position, brains[g].position) < simd_distance(brains[$1].position, brains[g].position) }
                if let h = host, brains[g].socialFree {
                    for k in [SocialKind.tag, .chase] where brains[g].socialStart(k, with: brains[h], sims[g]) { playStarted = true; playKind = k; break }
                }
                if !playStarted, stageT > PartyTuning.playStartMax { go(.done) }
            } else if !anySocial, stageT > 0.5 { go(.done) }
            else if stageT > PartyTuning.playMax + PartyTuning.playStop { go(.done) }
            else if stageT > PartyTuning.playMax, !playStopped { playStopped = true; for b in brains where b.social != nil { b.stop() } }
        case .off, .done: break
        }
    }
}
