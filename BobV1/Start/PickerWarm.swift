//
//  PickerWarm.swift
//  The hand-off from the opening story to the new game's first picker. The picker (AdoptionCenter, .first) is built UNDER the story from beat 6 on (or the moment the
//  player skips), so its 3D stage stands ready and nothing builds on the main thread while the story fades away; the story holds its last picture until `ready`.
//

import Foundation
import Observation

@MainActor @Observable final class PickerWarm {
    static let shared = PickerWarm()
    /// ContentView builds the first picker under the story once this is set.
    var requested = false
    /// The picker's Jelmiko is standing (AdoptionCenter.stageReady).
    var ready = false
    func reset() { requested = false; ready = false }
}
