//
//  PickerWarm.swift
//  The hand-off from the opening story to the new game's first picker. The picker (AdoptionCenter, .first) is built UNDER the story from beat 6 on (or the moment the
//  player skips), so its 3D stage stands ready and nothing builds on the main thread while the story fades away; the story holds its last picture until `ready`.
//

import Foundation
import Observation

@MainActor @Observable final class PickerWarm {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let shared = PickerWarm()
    /// ContentView builds the first picker under the story once this is set.
    var requested = false
    /// The picker's Jelmiko is standing (AdoptionCenter.stageReady).
    var ready = false
    /// Set when the story's fade over the picker starts: the picker is seen from here on (its Jelmiko's hello and hop wait for it, `waitRevealed`).
    var revealedAt: Date?
    /// True while the picker stands hidden under the story: a stage built now holds its greeting.
    var holding: Bool { requested && revealedAt == nil }
    func reset() { requested = false; ready = false; revealedAt = nil }
    /// Returns once the picker has been on screen for half of the story's 1 s fade (at once when no story holds it).
    func waitRevealed() async {
        for _ in 0..<1200 where requested && revealedAt == nil { try? await Task.sleep(nanoseconds: 50_000_000) }
        if let t = revealedAt { let left = t.addingTimeInterval(0.5).timeIntervalSinceNow; if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1e9)) } }
    }
}
