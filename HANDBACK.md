# tutorial-cover-r1 handback

## Cause
Tip cards ("Power-up!", "The Park", ...) are drawn in their own `TipWindow` at window level `.normal + 5` (BobV1/Start/TipCards.swift:~119-130, `TipWindowHost.install`), above the game window. The welcome-back cover (`WelcomeCoverArt`, GameScreen.swift:~469) and the launch curtain (`LaunchCurtain`, ContentView.swift:~43) are views INSIDE the game window, so the card was always above them. The walkthrough (`Tutorial.coverUp`, GameScreen.swift:1307) already hid itself under those covers; `TipBook` (BobV1/Start/TipBook.swift) had no such rule.

## Fix
- `TipBook.coverUp` (set at GameScreen.swift ~1308 to `LaunchGate.visible || TutorialSignals.welcomeCover`) and `TipBook.shown` (nil under a cover and for `coverFade` = 0.6 s after it lifts). The overlay, the window hit test, the tap-outside recognizer and `swallows` all use `shown`.
- No new card is offered while a cover is up (`tick`).
- A card up when a cover goes up (`noteCover`, called from `onChange(of: welcomeCover)` and every tick) keeps `current`, is NOT dismissed, and its "seen" flag is taken back at once (survives the app being killed while away). When the cover is down and the card's place is still the screen up, the flag is written back and the same card shows again. If its place is no longer up (screen closed / game reopened elsewhere), it is dropped with the flag unwritten, so it shows on the next visit to that place; a Got it stays answered.
- `welcomeCover` clearing is delayed 0.32 s into `TutorialSignals` so the 0.25 s fade-out is over (also helps the walkthrough).
- Cuddle: the always-on pill is gone. New tip card "cuddle" ("Cuddles", heart.fill, same text) in `TipBook.ids/cards`, placed like the room cards (top, `faces: true`, so it keeps off the faces), requested by `FocusHint` (now just `TipAnchor("cuddle", delay: 0.8)`). `TipContext.blocked(for:)`: the close-up holds every other card but lets "cuddle" through; "cuddle" also waits for a Bond hug (`FocusHint.suppressed`), the home walkthrough (new `TipContext.walkthrough`) and the usual busy states. It is in `TipBook.ids`, so "Show tips again" resets it. Cuddle gestures, hearts, haptics, purr untouched; `GameCare+BestHug.swift` only lost its pill re-post.
- Old counter key `FocusHintSeen` is no longer read.

## Tests (simulator iOS 27.2, created and deleted by me)
- TipBookTests + TutorialTests + GameMessageTests: 71 passed, 0 failed (final run). New: hide-under-cover and comes back; no offer under a cover; cover-then-leave leaves it unanswered; relaunch-safe flag; cover lift then close keeps flag; cuddle is the one close-up card.
- UI (BobV1UITests/TipCoverUITests): `testCuddleCardShowsOnceInTheCloseUp` passed (first close-up card, none on the second); `testPowerUpCardHidesUnderTheCoverAndComesBack` passed.
- scripts/check-date-ops.sh on the built Release-iphonesimulator BobV1.app: `OK: no Mach-O ... imports Foundation's Date.<= / Date.>=`.

## Screenshots (/private/tmp/claude-501/-Users-dmarshall94-Desktop-BobV1/e0755ccf-aeea-4c40-b871-1f1d2b621362/scratchpad/tutorialcover/)
- powerup_1_card, powerup_2_return_0..4 (cover, no card), powerup_3_after_lift_1..4 (cover still up on the starved simulator, no card), powerup_4_card_back_after_lift (card back once the cover is gone).
- cuddle_1_first_open, cuddle_2_after_got_it, cuddle_3_second_open (no card). Note: cuddle_2 was captured 2 s after the tap but still shows the card (a stale simulator frame); the test asserts the element is gone right after and cuddle_3 (second launch) shows none.

## Simulator note
On this loaded simulator the welcome-back cover stayed up for about 38 s (instrumented log: cover=true 38 s, then settle, then the card back). The card was hidden for all of it (powerup_3_after_lift_1..4). In powerup_4 the card is back while the cover picture is still being painted: the starved main thread had not yet drawn the 0.25 s fade; state at that moment was cover=false and 0.6 s settle over. On a device the fade is shorter than the 0.6 s settle.

## Not done
- The Park card itself could not be reproduced in the simulator: the Park trip showed a white screen / never reached the card within 7 minutes on this loaded simulator. The Park case is covered by the unit tests (cover then screen closed leaves the flag unwritten); the Power-up screenshots show the same mechanism on the real app.
