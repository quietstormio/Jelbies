//
//  MicPress.swift
//  One voice press as the speech input sees it: has the finger already lifted? (A press whose own release set the "settling" flag
//  must not wait for that flag to clear before its engine starts: only its own stop / abort, which runs after the start, clears it.)
//

import Foundation
import QuartzCore

@MainActor
final class MicPress {
    private(set) var isReleased = false
    /// When the finger lifted (`CACurrentMediaTime`).
    private(set) var releasedAt: TimeInterval?

    nonisolated init() {}
    nonisolated deinit {}

    /// Stamps the first release only (every release / cancel path calls this).
    func markReleased(now: TimeInterval = CACurrentMediaTime()) {
        guard !isReleased else { return }
        isReleased = true; releasedAt = now
    }

    /// How much of the post-roll is still to wait when `stop()` runs: the post-roll counts from the RELEASE, so a stop that only ran
    /// after a slow `start` has already spent part (or all) of it. A press with no release stamp waits the full post-roll.
    func postRollLeft(_ postRoll: TimeInterval, now: TimeInterval = CACurrentMediaTime()) -> TimeInterval {
        guard let r = releasedAt else { return postRoll }
        return max(0, r + postRoll - now)
    }

    /// A `start` waits for the previous command's teardown while `settling`, except when the settle was raised by THIS press's own release
    /// (the finger lifted before `start` was entered) and no engine is up or coming up: then nothing earlier is tearing down, the wait
    /// could only be ended by this press's own stop, which waits for this start (a 3 s hang until the guard).
    nonisolated static func startMustWait(settling: Bool, ownPressReleased: Bool, engineBusy: Bool) -> Bool {
        settling && !(ownPressReleased && !engineBusy)
    }
}
