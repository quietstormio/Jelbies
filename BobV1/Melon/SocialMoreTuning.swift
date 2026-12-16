//
//  SocialMoreTuning.swift
//  social-more-r1 (owner 2026-11-16: "more group emotes at park and amongst each other"): group emotes about 2x as often, pair emotes about 1.5x, at home and at the park.
//  Only the waits between socials change (no body motion, no new emote): a multiplier < 1 shortens the wait, so the time comes out of idle standing / wandering.
//  Home and park have their own constants (the park's are on top of ParkPlayTuning.socialWaitMul). `SocialMore.on = false` (`-SocialMore old`) gives the previous rates for a before / after.
//

import Foundation

nonisolated enum SocialMore {
    private static func flag(_ key: String) -> Bool {
        guard DevArgs.enabled, let v = UserDefaults.standard.string(forKey: key) else { return true }
        return !["0", "no", "false", "old", "off"].contains(v.lowercased())
    }
    nonisolated(unsafe) static var on: Bool = flag("SocialMore") && ProcessInfo.processInfo.environment["SOCIAL_MORE_OFF"] == nil          // (SOCIAL_MORE_OFF=1 in the test environment: the previous rates, to tell which red test is red without this round)
    /// Group (hug, cheer, conga, circle) wait for a crowd + cooldown after one, scaled by this. The rare treats (congaLine / ringDance, EmoteTuning) keep their own minutes-long cooldown (GroupEmoteTests.testTreatsAreRareAndRespectBusy pins >= 170 s).
    static let homeGroupWait: Float = 0.3, parkGroupWait: Float = 0.1
    /// Pair sessions: the brain-wide and the pair cooldown after one (SocialTuning.brainCooldown / pairCooldown) scaled by this.
    static let homePairWait: Float = 0.45, parkPairWait: Float = 0.8
    /// Extra pair rolls: a standing, free Jelmiko rolls the ordinary pair pick (SocialTuning.pickChance, cooldowns and partner rules all unchanged) this often (seconds, drawn each time) besides the scheduler's own picks.
    /// The scheduler's pick cadence, not the waits, limited the pair rate: a group takes the three of them for ~25 s. Only how often the existing pair emotes are asked for.
    static let homePairRoll: (Float, Float) = (4, 8), parkPairRoll: (Float, Float) = (9, 18)
}

extension BlobBrain {
    var moreGroupWaitMul: Float { SocialMore.on ? (outingPlay ? SocialMore.parkGroupWait : SocialMore.homeGroupWait) : 1 }
    var morePairWaitMul: Float { SocialMore.on ? (outingPlay ? SocialMore.parkPairWait * (ParkPlayTuning.friendlierNew ? ParkPlayTuning.pairCadence : 1) : SocialMore.homePairWait) : 1 }          // (parkfriend-r1: the park's a little shorter)
}

extension BlobBrain {
    /// parkfast-r1: a visit has begun (park playing): the first social and the first extra pair roll come within a few seconds instead of ~10 (park only, `-ParkFaster old` = off).
    func parkVisitBegan() {
        guard outingPlay, ParkPlayTuning.fasterNew else { return }
        socialBook.cooldown = min(socialBook.cooldown, rand(ParkPlayTuning.fastFirstCooldown.lowerBound, ParkPlayTuning.fastFirstCooldown.upperBound))
        socialBook.pairRoll = 0; socialBook.pairRollLimit = min(socialBook.pairRollLimit, rand(ParkPlayTuning.fastFirstRoll.lowerBound, ParkPlayTuning.fastFirstRoll.upperBound))
    }
}

extension BlobBrain {
    /// Per tick while no session is on him (BlobSocial.swift socialTick): the extra pair roll above.
    func socialPairWatch(_ sim: SoftBody, _ dt: Float) {
        guard SocialMore.on, anticsEnabled, socialFree, !reserved, toy.waitUID < 0, toy.chaseSpot == nil, idleDeepNight < 0.5 else { return }
        socialBook.pairRoll += dt
        guard socialBook.pairRoll >= socialBook.pairRollLimit else { return }
        let r = outingPlay ? SocialMore.parkPairRoll : SocialMore.homePairRoll
        let k: Float = outingPlay && ParkPlayTuning.friendlierNew ? ParkPlayTuning.pairCadence : 1          // (parkfriend-r1)
        socialBook.pairRoll = 0; socialBook.pairRollLimit = rand(r.0, r.1) * k
        if mixSoccerUrge(sim) { return }          // (MoveMix round 3b: a free body also looks for a ball pass here, every 4-8 s: the others are rarely free at his scheduler pick)
        _ = socialMaybeStart(sim)
    }
}

extension BlobBrain {
    /// park-friend-r2: the wait multiplier of a pair session that ends with a first-visit player's Jelmiko in it (either body); 1 everywhere else.
    func firstPairMul(_ s: SocialSession) -> Float {
        guard ParkPlayTuning.firstVisitNew, outingPlay, !s.kind.isGroup else { return 1 }
        let pid = s.idA == steerID ? s.idB : s.idA
        return socialBook.parkFirst || socialBrain(pid)?.socialBook.parkFirst == true ? ParkPlayTuning.firstWaitMul : 1
    }
}
