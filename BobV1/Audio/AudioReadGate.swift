//
//  AudioReadGate.swift
//  Pure clocks that decide WHEN `AudioHub.tick()` may ask an AVAudioPlayer something (isPlaying / currentTime). Each gate only ever removes reads
//  the tick used to make on every pass; what is done with an answer is unchanged. (A player read is a main-thread call into the audio daemon:
//  20 to 110 ms of every second in the simulator, see perfbase/BASELINE.md; and it blocks while the session category is being switched.)
//

import Foundation

/// The crossfade clock: the director's own clock (sum of dt) is re-synced from the playing file's `currentTime` so a frame hitch cannot outrun the file.
/// Far from the crossfade a sync every `every` seconds is enough; inside `window` seconds of it the sync stays on every tick (the crossfade starts on the
/// same tick as with a read per tick); after a clamped frame (a stall longer than the dt clamp), a new track or a held tick it reads at once.
nonisolated struct CrossfadeClockGate: Sendable {
    static let every = 0.5, window = 5.0
    private var since = 1000.0
    /// `remaining`: seconds until the director starts the next track (nil: nothing to time). `clamped`: the raw frame delta was cut by the dt clamp.
    mutating func shouldRead(dt: Double, remaining: Double?, trackChanged: Bool, clamped: Bool) -> Bool {
        since += dt
        guard let r = remaining else { return false }
        if trackChanged || clamped || r <= Self.window || since >= Self.every { since = 0; return true }
        return false
    }
    /// Next call reads (a held tick, a resume).
    mutating func invalidate() { since = 1000 }
}

/// The watchdog's "is the music heard": a heard (true) answer is trusted for `every` seconds; a not-heard (false) answer is asked again on every tick, so a
/// stale false can never start a recovery that a fresh read would not. `key` changes (room music vs scene) and `invalidate()` (the watchdog was reset) force a read.
nonisolated struct HeardGate: Sendable {
    static let every = 0.5
    private var since = 1000.0
    private var cached = false
    private var key = 0
    mutating func heard(dt: Double, key k: Int, read: () -> Bool) -> Bool {
        since += dt
        if k == key, cached, since < Self.every { return true }
        key = k; since = 0; cached = read()
        return cached
    }
    mutating func invalidate() { since = 1000; cached = false }
}

/// A plain interval gate (accumulates dt; first call fires).
nonisolated struct IntervalGate: Sendable {
    let every: Double
    private var since = 1000.0
    init(every: Double) { self.every = every }
    mutating func fire(dt: Double) -> Bool { since += dt; if since >= every { since = 0; return true }; return false }
}
