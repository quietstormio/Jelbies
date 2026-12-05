# Jelmiko sound style

Written 2026-11-02 after the user said the rain sigh "is not good" and asked that sounds stay consistent for the species. The user likes the existing voice and cannot describe it, so the shipped files are the reference.

## What a Jelmiko sounds like (plain English)
A Jelmiko is a tiny, soft, round-sounding baby creature. Its voice is a smooth hummed note, a bit like a small flute or a soft "oo/ee" coo, with a gentle pitch slide: happy chirps glide up, sad ones droop down, babbles are a short run of two to four of these notes like a question. There is no breath, hiss, rasp or human-throat sound, no sharp squeal, and nothing loud. Snores are the same voice, an "hnn" in and a "puuu~" out, very quiet. Each character has its own pitch and softness (Moss deep and mellow, Pip bright and quick, Lavender airy), but they are clearly the same kind of creature.

The voice files were SYNTHESIZED IN CODE (numpy formant synth, `~/BobV1_sounds/2026-10-18/synth.py`, per-character timbre in `~/BobV1_sounds/2026-10-22/voices/voice_synth.py`), not ElevenLabs, so there is no original prompt. The prompt template below is derived from the measurements.

## Measured band (BobV1/Audio/Resources; f0 = voiced pitch, centroid = spectral centre of mass)
| Voice | f0 median (10-90%) | length | centroid | energy 2-5 kHz |
|---|---|---|---|---|
| jelly1 Bob | chirp 405-576 Hz (335-672), babble 437 (402-618) | chirp 0.3-0.44 s, babble 1.44 s | 600-1255 Hz | 0-29% (babble 8%) |
| jelly2 Pip | chirp 558-825 (475-1100), babble 612 (573-858) | 0.25-0.35 s, babble 1.16 s | 1040-2330 (babble 1005) | babble 8% |
| jelly3 Moss | chirp 288-405 (225-470), babble 306 (285-440) | 0.37-0.51 s, babble 1.74 s | 480-585 (babble 626) | 0-2% |
| jelly4 Lavender | chirp 510-723 (393-824), babble 538 (490-747) | 0.32-0.46 s, babble 1.51 s | 660-1225 (babble 950) | babble 15% |
| snores 1-4 | 320-650 Hz | 1.35 s | 430-890 | 0-5% |
| jelly8 Opal (soft shimmer, 2026-11-18) | chirp 456-629 (happy / sad medians; the 10-90 % spread is not in the report), babble 481, pooled 487 | chirp 0.30-0.44 s, babble 1.48 s (calls 0.35-0.46 s, wheee 1.07 s, lala 1.37 s) | 672-1209 (babble 757) | chirp 0-5.8%, babble 5.4% (calls 0-6.7%) |
| snores / coos jelly8 | snore 443 (both), coos 427-474 | snore 1.35 s, coos 0.76-0.95 s | snore 512, coos 493-525 | 0% |

A new Jelmiko vocal fits when ALL hold:
- voiced f0 median 290-830 Hz (most sit 300-650), clean pitch track (pitch found in most frames);
- spectral centroid 450-1300 Hz;
- energy 2-5 kHz at most 15% of the total (target under 5%);
- length 0.3-0.5 s for a one-note sound, 1.0-1.8 s for a babble/group sound.
Measure with `python3 -I` + ffmpeg (see the script idea: autocorrelation f0, FFT centroid, ebur128 loudness). A human voice or breath fails this test (the old sigh: centroid 1600 Hz, 18% in 2-5 kHz, no pitch).

## Prompt template for ANY Jelmiko vocal (ElevenLabs sound effects)
```
tiny cute baby creature voice, <the sound: e.g. one soft rounded "hic" coo / a soft relieved "phew" coo that sinks slightly in pitch>, soft rounded flute-like hum, warm low-mid pitch around <350-600> Hz, like a small plush toy cooing, no human voice, no breath, no air noise, no hiss, no squeal, no sharp click, clean and quiet
```
Rules learned: say "creature" and "coo/hum", never "sigh/sneeze/breath/laugh-type words" without the creature + hum wording (the model then makes a human). Add "muffled, dark, mellow" if a candidate is too bright. Generate 2-3 candidates (0.5 s minimum duration, 0.5-1.4 s typical), measure, pick the one inside the band. "Group" sounds: do not ask for several voices (the model makes a thin high choir); ask for one soft coo.

## Non-vocal SFX (chimes, swishes, pats, boops, bubbles, thunder, rain, squeaks)
- Soft, plush, rounded, low-mid. No clown honks, no sharp squeaks, no horn tones, no clicks.
- Energy 2-5 kHz at most 15% of the total, centroid under 2.5 kHz for anything touch-related (touch wobble/squish/polish ~500-650 Hz). Chimes and bubbles may be brighter but quiet.
- For a squeak, describe a cloth or soft rubber "fwip", low-mid, no squeal.
- Only change what the user flags: the cuddle wobble/squish originals were liked and are restored; only the bath polish swipe was redone.

## Loudness targets (m4a, AAC 96 kbps mono 44.1 kHz, fades of 5 ms in / 40 ms out)
- Voice chirps/babbles about -11 to -16 LUFS integrated, peak -3 dBFS (the game plays them with a gain); short emote vocals -15 to -19 LUFS; snores -22 LUFS (peak -14 dBFS; were -32, inaudible with the 0.12 gain: 2026-11-05 now +10 dB in the file and gain 0.55, about -28 LUFS at the speaker), sleep coos -22 LUFS; storm sigh -24 LUFS; touch sounds -20 to -28 LUFS; peaks never above -3 dBFS.
- Clips under about 0.4 s read -70 LUFS on the meter; match those by peak (-3.5 to -6 dBFS).

## Which voice each character uses
`JellyVoiceSet.file(character:_:variant:)` (AudioCatalog.swift) picks `chirp_jelly{n}_{happy|sad}`, `babble_jelly{n}` and the context voices `<type>_jelly{n}[_v2|_v3]` with n = min(character, 6) + 1, via the character in the slot (`JellyRoster.character(slot)`):
- Bob (0) -> jelly1; Pip (1) -> jelly2; Moss (2) -> jelly3; Lavender (3) -> jelly4; Teddy (4) -> jelly5 (about 380 Hz, round); Pearl (5) -> jelly6 (airy, 580 Hz); Panda (6) -> jelly7 (about 340 Hz). The three newer species got their own chirp, babble and round-1 context voices on 2026-11-05.
- Context voices (`JellyVoice`, played by `AudioHub.contextVoice`, home room only, through the same gap and hush as the ambient chirp so they add variety rather than volume): curious, ooh, hum, hello, yawn, yay, uhoh (each with _v2/_v3 for the four base voices, picked so a repeat differs), and batch B: hmm, wheee, tasty, aww, huh, pfft, lala, eep, mmhmm, nyoo. Batch B exists for the first four only: Teddy borrows Bob's (played at rate 0.87), Pearl Lavender's, Panda Moss's.
- Snores and sleep coos (`snore_jelly{n}_*`, `sleep_coo_jelly{n}_*`) exist for the first four only (`JellyVoiceSet.count`); Teddy, Pearl and Panda use Lavender's (`baseIndex`). Rendered by new_voices_synth.py / round2_synth.py (AAC 96 kbps mono 44.1 kHz). Opal has her own (below).
- NO giggle, laugh or tee-hee clips, ever (owner 2026-11-29: "Remove all giggles, I don't like those sounds"): the giggle voice, the bubble-wand chirp clips and `SFX.bubbleChirp` are gone; the playful moments use the happy chirp (wheee for zoomies / run). `NoGiggleSoundTests` guards it.
- Opal (12) -> jelly8, its own full set (`JellyVoiceSet.opalSet`): chirps, babble, the 7 round-1 calls, the 9 batch-B calls, 2 snores and 3 sleep coos (24 files, no _v2 / _v3), at a 495 Hz centre between Bob and Lavender. Synthesized 2026-11-18 with the same formant synth plus Opal's soft shimmer: a second copy detuned about +-0.35% at 0.25-0.5 of the level, chosen per file so the beat is 2.8-4.7 dB, plus a slow vibrato and an i -> u glide. Recipe: `~/BobV1_sounds/2026-11-18/opal/opal_voice_synth.py --soft=0.5`, per-file levels in `soft_sh2.json`. A kind added later without an Opal file borrows Pearl's (`opalKinds`). Every other id >= 7 still uses Panda's set (unchanged).

## Where this applies
New vocal in the emotes: `emote_hic_1`, `emote_woozy_1`, and `storm_relief_sigh` follow this guide (redone 2026-11-02). The old `cheer_small_*` crowd cheer was removed on 2026-11-23 (the owner did not like it); nothing plays a crowd cheer now.

## Special-move sounds (2026-12-04)
The owner's approved "take 2" review set (`~/BobV1_sounds/2026-12-04-sigmoves-take2/`: synthesized, mono, leveled to -20 LUFS, 0.57-1.97 s) is in the game as `BobV1/Audio/Resources/sigmove_<species>_<move>_1.m4a` (AAC 128 kbps mono 44.1 kHz, transcoded from the mp3s, nothing else done to them), `SFX.sigBlueFlash` ... `SFX.sigPennyShine` (28 cases, prefix `sigmove_`). `BlobBrain+SigMoveSound.swift` holds the table: each clip plays ONCE per performance by its species through `AudioHub.shared.play` (same `jelly:` / `x:`, volume `AudioMix.sigMoveVolume`, rate 1, no random pitch), `start` seconds into the move's clock (`idleState.phaseT`, after the turn to the camera) so its first cue lands on the beat the review recording's beat sheet names. The clip replaces the generic effect cues the move fired (`.sparkle`, `.squish`, `.wobble`, `.boop`, `.bubblepop`, `.coin`, and for Taro `.jump` / `.squish`, for Pip's Tail wag `.emoteTail`, for the roarers `.emoteRoar`); a replaced squish / boop / wobble keeps its haptic (`AudioHub.hapticOnly`). Only the owner species plays a clip: Pearl's Flutter hop, a Bob in ears roaring, Pip's flourish and every move without a clip keep today's sounds. Level: `SFX.gain` = `AudioMix.sigMoveGain` = 1 and volume 1, i.e. the approved file at full file level (about -20.6 LUFS looped, vs a happy chirp at -11.7 LUFS x 0.7 = about -14.8 LUFS as played; the old `.sparkle` cues played at -25 to -32). That is 5.8 LU under the chirp, not the 2-4 LU asked for: a file cannot play louder than full scale of its own level, and re-leveling the approved files was ruled out.

| Species | Move | Resource | Starts at (s into the move) |
|---|---|---|---|
| Bob | Blue flash | sigmove_blue_blue_flash | 0.35 |
| Pip | Tail wag | sigmove_lemondrop_tail_wag | 0.20 |
| Moss | Antenna shake | sigmove_matcha_antenna_shake | 0.55 |
| Moss | Hover | sigmove_matcha_hover | 0.38 |
| Lavender | Flutter hop | sigmove_taro_flutter_hop | 0.35 |
| Teddy | Roar | sigmove_teddy_roar | 0.75 |
| Pearl | Pearly wings | sigmove_pearl_pearly_wings | 0.20 |
| Panda | Roar | sigmove_panda_roar | 0.75 |
| Tiger | Tiger roar | sigmove_tiger_roar | 0.60 |
| Berry | Berry bloom | sigmove_berry_berry_bloom | 0.20 |
| Marble | Ribbon swirl | sigmove_marble_ribbon_swirl | 0.40 |
| Goldie | Golden gleam | sigmove_goldie_golden_gleam | 1.05 |
| Silver | Mirror shine | sigmove_silver_mirror_shine | 1.25 |
| Opal | Rainbow glow | sigmove_opal_rainbow_glow | 0.10 |
| Moomoo | Patchy jiggle | sigmove_moomoo_patchy_jiggle | 0.00 |
| Cocoa | Cosy snuggle | sigmove_cocoa_cosy_snuggle | 0.50 |
| Rosie | Rosy blush | sigmove_rosie_rosy_blush | 0.30 |
| Sunset | Sunset glow | sigmove_sunset_sunset_glow | 1.10 |
| Ruby | Ruby glow | sigmove_ruby_ruby_glow | 0.55 |
| Stargazer | Moonlit sway | sigmove_stargazer_moonlit_sway | 0.45 |
| Sugar Cloud | Candy swirl | sigmove_sugarcloud_candy_swirl | 0.35 |
| Ocean | Tide sway | sigmove_ocean_tide_sway | 0.40 |
| Fizzy Pop | Fizzy bounce | sigmove_fizzy_fizzy_bounce | 0.10 |
| Lagoon | Lagoon glow | sigmove_lagoon_lagoon_glow | 0.20 |
| Clover | Clover glow | sigmove_clover_clover_glow | 0.35 |
| Sapphire | Sapphire glow | sigmove_sapphire_sapphire_glow | 1.75 |
| Daydream | Daydream glow | sigmove_daydream_daydream_glow | 0.50 |
| Penny | Penny shine | sigmove_penny_penny_shine | 0.80 |

The start times come from the review recordings' beat sheets against each move's own timeline in code; those recordings are 4 s windows (some begin mid-move, some hold two taps), so the starts are good to about +-0.2 s, least certain for Opal, Rosie, Lagoon, Clover, Berry, Lemon Drop, Sunset and Taro.

A new species needs a clip for its signature move (`SigMoveSoundTests.testEverySpeciesHasAClipForItsSignatureMove` fails otherwise). No giggle, laugh or sneeze sounds.
