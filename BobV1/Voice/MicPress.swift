//
//  MicPress.swift
//  One voice press as the speech input sees it: has the finger already lifted? (A press whose own release set the "settling" flag
//  must not wait for that flag to clear before its engine starts: only its own stop / abort, which runs after the start, clears it.)
//

import Foundation

@MainActor
final class MicPress {
    private(set) var isReleased = false

    nonisolated init() {}
    nonisolated deinit {}

    func markReleased() { isReleased = true }

    /// A `start` waits for the previous command's teardown while `settling`, except when the settle was raised by THIS press's own release
    /// (the finger lifted before `start` was entered) and no engine is up or coming up: then nothing earlier is tearing down, the wait
    /// could only be ended by this press's own stop, which waits for this start (a 3 s hang until the guard).
    nonisolated static func startMustWait(settling: Bool, ownPressReleased: Bool, engineBusy: Bool) -> Bool {
        settling && !(ownPressReleased && !engineBusy)
    }
}
