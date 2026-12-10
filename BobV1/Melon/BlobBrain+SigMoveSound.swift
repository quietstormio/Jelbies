//
//  BlobBrain+SigMoveSound.swift
//  The special-move sounds (owner 2026-12-04, "put the sounds on the special moves"): the 28 approved clips of ~/BobV1_sounds/2026-12-04-sigmoves-take2 (one per species' signature move,
//  plus Matcha's Hover), each played ONCE per performance by its species, `start` seconds into the move's own clock (`idleState.phaseT`: seconds after the turn to the camera, the clock
//  every `run*` below reads). A clip carries its own effect layer (and the voice, for the roars, the tail wag, the flutter hop), so it REPLACES the generic cues its move fired
//  (`.sparkle`, `.squish`, `.wobble`, `.boop`, `.bubblepop`, `.coin`, `.jump`, `.emoteTail`, `.emoteRoar`); a replaced squish / boop / wobble keeps its haptic (`AudioHub.hapticOnly`).
//  The play goes through `AudioHub.play` like every other effect (same `jelly:` / `x:`), so mute, asleep, ducking and the hush all apply, in the room, on a command and in the Spring's preview.
//  `start` is where the clip's first cue lands on the move's matching beat (the review recordings' own beat sheet, README.txt, against the move's timeline in code; docs/SOUND_STYLE.md).
//

import Foundation

enum SigMoveSound {
    struct Clip {
        let species: Int
        let kind: IdleKind
        let sfx: SFX
        /// Seconds into the move (phaseT) at which the clip starts.
        let start: Float
    }
    /// One level for all 28 (SFX.gain and the call's volume: AudioMix.sigMoveGain / sigMoveVolume; rate 1, no random pitch). Measured, see docs/SOUND_STYLE.md.
    static let volume = AudioMix.sigMoveVolume

    /// species id (JellyRoster), move, clip, start. The roar rows are the one move (`.roar`) told apart by who roars.
    static let clips: [Clip] = [
        Clip(species: 0, kind: .blueFlash, sfx: .sigBlueFlash, start: 0.35),
        Clip(species: 1, kind: .tailWag, sfx: .sigTailWag, start: 0.20),
        Clip(species: 2, kind: .antennaShake, sfx: .sigAntennaShake, start: 0.55),
        Clip(species: 2, kind: .alienHover, sfx: .sigHover, start: 0.38),
        Clip(species: 3, kind: .flapHop, sfx: .sigFlutterHop, start: 0.35),
        Clip(species: JellyRoster.teddyID, kind: .roar, sfx: .sigRoarTeddy, start: 0.75),
        Clip(species: JellyRoster.pearlID, kind: .pearlyWings, sfx: .sigPearlyWings, start: 0.20),
        Clip(species: JellyRoster.pandaID, kind: .roar, sfx: .sigRoarPanda, start: 0.75),
        Clip(species: JellyRoster.tigerID, kind: .roar, sfx: .sigRoarTiger, start: 0.60),
        Clip(species: JellyRoster.berryID, kind: .berryBloom, sfx: .sigBerryBloom, start: 0.20),
        Clip(species: JellyRoster.marbleID, kind: .ribbonSwirl, sfx: .sigRibbonSwirl, start: 0.40),
        Clip(species: JellyRoster.goldID, kind: .goldenGleam, sfx: .sigGoldenGleam, start: 1.05),
        Clip(species: JellyRoster.silverID, kind: .mirrorShine, sfx: .sigMirrorShine, start: 1.25),
        Clip(species: JellyRoster.opalID, kind: .rainbowGlow, sfx: .sigRainbowGlow, start: 0.10),
        Clip(species: JellyRoster.mooID, kind: .puddingJiggle, sfx: .sigPatchyJiggle, start: 0.0),
        Clip(species: JellyRoster.cocoaID, kind: .cosySnuggle, sfx: .sigCosySnuggle, start: 0.50),
        Clip(species: JellyRoster.blushID, kind: .rosyBlush, sfx: .sigRosyBlush, start: 0.30),
        Clip(species: JellyRoster.sunsetID, kind: .sunsetGlow, sfx: .sigSunsetGlow, start: 1.10),
        Clip(species: JellyRoster.rubyID, kind: .rubyGlow, sfx: .sigRubyGlow, start: 0.55),
        Clip(species: JellyRoster.midnightID, kind: .moonlitSway, sfx: .sigMoonlitSway, start: 0.45),
        Clip(species: JellyRoster.cottonCandyID, kind: .candySwirl, sfx: .sigCandySwirl, start: 0.35),
        Clip(species: JellyRoster.oceanID, kind: .tideSway, sfx: .sigTideSway, start: 0.40),
        Clip(species: JellyRoster.lemonLimeID, kind: .zestyBounce, sfx: .sigFizzyBounce, start: 0.10),
        Clip(species: JellyRoster.lagoonID, kind: .lagoonGlow, sfx: .sigLagoonGlow, start: 0.20),
        Clip(species: JellyRoster.emeraldID, kind: .cloverLuck, sfx: .sigCloverGlow, start: 0.35),
        Clip(species: JellyRoster.sapphireID, kind: .sapphireGlow, sfx: .sigSapphireGlow, start: 1.75),
        Clip(species: JellyRoster.amethystID, kind: .daydreamFloat, sfx: .sigDaydreamGlow, start: 0.50),
        Clip(species: JellyRoster.bronzeID, kind: .pennyShine, sfx: .sigPennyShine, start: 0.80),
        Clip(species: JellyRoster.roseGoldID, kind: .roseGleam, sfx: .sigGoldenGleam, start: 1.05),          // (the existing Goldie / Silver clips again: no new sound)
        Clip(species: JellyRoster.titaniumID, kind: .titaniumShine, sfx: .sigMirrorShine, start: 1.25),
    ]

    /// The clip of `species` (a JellyRoster species id) for this move; nil = none (that species' other moves, a shared move done by someone else).
    static func clip(kind: IdleKind, species: Int) -> Clip? { clips.first { $0.kind == kind && $0.species == species } }

    /// `idleState.steps` bits: the clip has played, and (Fizzy only) the running `.bounce` is the Fizzy bounce, not an ordinary one.
    static let playedBit = 1 << 20, armedBit = 1 << 21
}

extension BlobBrain {
    /// This brain's species id for the move guards (-1 = never told).
    var sigSpeciesID: Int { species >= 0 ? JellyRoster.species(species) : -1 }

    /// The clip this brain plays for `kind`, if any.
    func sigClip(_ kind: IdleKind) -> SigMoveSound.Clip? { SigMoveSound.clip(kind: kind, species: sigSpeciesID) }

    /// Called every tick of a move with its clock `t` (idleState.phaseT): plays the species' clip once, the first tick at or after its start.
    func sigClipTick(_ kind: IdleKind, _ t: Float) {
        guard idleState.steps & SigMoveSound.playedBit == 0, let c = sigClip(kind), t >= c.start else { return }
        idleState.steps |= SigMoveSound.playedBit
        AudioHub.shared.play(c.sfx, jelly: steerID, x: px, volume: SigMoveSound.volume, rate: 1)
    }
}
