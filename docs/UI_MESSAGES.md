# UI messages: banner vs big card

Owner rule (2026-12-14): "That style is for messages, the big box you originally have is for tutorial and instructions."

- **Big card** (`TipBook` / `CoachCard`: icon, title, body, "Got it" / "Next") = **tutorials and instructions only**. It teaches how to use something and is shown once.
- **Banner** (`GameMessageCenter.post(_:icon:identifier:)`, the slim one-line cream pill at the top left under the HUD) = **every message, notification, reward or status**: the daily streak ("Day 3 streak! +60 JellyCoins"), the rare-colour notice, purchase toasts, refusals, results.

How a reward banner behaves (the streak is the model): pay when the banner actually appears (`onShown`), wait for the readiness gate (no cover, no welcome / tour, home room), queue behind any line already up (the bar never stacks two), success haptic and coin sound on payment.

Enforcement: `MessageStyleTests` fails if `TipBook.ids` holds an id that is not in its explicit tutorial allow-list, and if the streak goes anywhere but the banner. Adding a `TipBook` id means adding it to that allow-list with a note that it is an instruction.
