> **Feature lock (2026-10-25):** Jelmiko 1.0 is the first release; no new features, fixes and polish only. See [RELEASE-1.0.md](RELEASE-1.0.md).

# Blob Species

## Current species (1.0, 2026-11-09)

Seven characters are in the game, all on Bob's locked base body (two more, Tiger and Berry, exist in code only and are offered nowhere yet: see "Tiger and Berry" below). At most **three** live at home at once (`JellyRoster.maxCount`).

| Character | Colour | Signature | How you get it |
|---|---|---|---|
| **Bob** | Blue | None | Free first Jelmiko, or adopt |
| **Pip** | Yellow | Pointed tail plus rounded orange spikes down the back | Free first Jelmiko, or adopt (600 JellyCoins) |
| **Moss** | Green | Two jiggly antennas | Free first Jelmiko, or adopt (600 JellyCoins) |
| **Lavender** | Purple | Wings | Free first Jelmiko, or adopt (600 JellyCoins) |
| **Teddy** | Light brown, cream belly | Round bear ears + pom tail | Jelly Spring, 4,000 JellyCoins |
| **Pearl** | White | Wings | Jelly Spring, 4,000 JellyCoins |
| **Panda** | Black and white | Black ears, eye patches, limbs, saddle and pom tail | Jelly Spring, 6,000 JellyCoins |

- Prices live in `AdoptionPrice` (`Start/StartFlow.swift`): every adoption after the free first costs a flat 600 (`AdoptionPrice.original`), +300 for a rare daily colour (never on a special); specials (`AdoptionPrice.special`) cost 4,000 / 6,000 / 8,000 by place in the tab (Critters Teddy 4,000, Panda 6,000, Moomoo 8,000; Classics stay 600; `AdoptionPrice.special(for:)`) whichever slot they fill.
- Teddy, Pearl and Panda are "adopt more only": the first Jelmiko is always one of the four starters (the free welcome gift), and a special is offered only once one Jelmiko is already home and the room is not full.
- The older sections below were written while Teddy, Panda and Pearl were look-only; where they say "not yet offered" or "unlock TBD", this section is current.

## Species signature rule (user decision, 2026-10-26)

Signature features belong to a colour **species**, not to individual characters. A signature **never appears on another colour**.

| Species (colour) | Signature |
|---|---|
| Purple / lavender (incl. park plum) | Wings (fold under worn items, flap-hops, short flights) |
| Yellow | Pointed body-mesh tail plus 7 rounded orange spikes down the back onto the tail, none on the head (Pip's approved "pro8"; hidden under enclosing hats). Enum case `JellyFeature.spines`. |
| Green (incl. park mint, lime) | Two jiggly jelly antennas (body vertices, own soft motion); never tucked: they poke up through every hat (a tall hat such as the top hat or chef hat only raises their roots onto its crown) |
| Blue and every other colour | None |

### Teddy (look phase 2026-10-31; now sold in the Jelly Spring, see the table above)

Character 4, light brown with a lighter cream belly, signature = two round bear ears + a small puffy pom tail (`JellyFeature.ears`, `Features/TeddyFeature.swift`). It is NOT in the intro, the Jelly Spring picker, the starter roster, park visitors or any generator; it only spawns through the `-ForceSpecies teddy` (this launch only, slot 0, never saved) or `-SetRoster teddy` launch flags. Ears and pom are separate meshes bound to the egg surface (the body is never reshaped). Hat rule: an ear that clears the worn hat stays (with a nudge in / down the head if needed), an ear a snug hat would clip tucks away, the ear headbands (cat / frog / bunny) tuck the bear ears, and the pom tucks under pieces that cover the lower back (cape, backpack, ...). The belly is the blue-belly shader patch (`BlueBelly.swift`, branch g-bluebelly) in a warm cream tone (tone 3, mode 33).

### Panda (look phase 2026-11-03; now sold in the Jelly Spring, see the table above)

Character 6 (`JellyRoster.pandaID`), a soft warm-white body with black markings. Signature = black round bear ears + black eye patches + black arms and feet + a black shoulder saddle (over the shoulders and across the back into the arms; the chest and tummy stay white) + a black puffy pom tail. Same in-body ears and pom as Teddy (`JellyFeature.ears`, `Melon/TeddyBean.swift`; the ear shape is unchanged). Like Teddy and Pearl it is NOT in the intro, the Jelly Spring picker, the starter roster, park visitors or any generator (no park colour matches its palette); it only spawns through `-NewGame bob,panda`, `-SetRoster panda` or `-ForceSpecies panda`. Unlock: Jelly Spring, 6,000 JellyCoins (Pearl 4,000). The markings are shader masks on the body plus a second charcoal draw of the ears / pom / walking limb pieces (`Melon/PandaMarks.h`, body modes 51 / 52, in the matte, bath and jersey shaders; look in `Features/PandaLook.swift`). Voice: shares Lavender's (see SOUND_STYLE.md); the widget / Siri intents show it as Lavender, like Teddy and Pearl (`WidgetBridge.colorName` clamps to 4 colours).

### Tiger and Berry (look phase 2026-11-16; NOT offered anywhere yet)

Characters 7 and 8 (`JellyRoster.tigerID`, `JellyRoster.berryID`), from the user's "Jelmiko Lineup" board. Both are the plain body (`JellyFeature.none`): no ears, no tail, no wings, no change to the body mesh.

- **Tiger**: orange with rust stripes: three on the crown, two on each cheek and three bands across the back. The board: "No ears, no tail."
- **Berry**: soft pink with cream seeds dotted over the body (none on the face) and a leafy green top. The board's tiny stem nub is a 3D piece for a later round: this phase paints the leaf only.

Neither is in the intro, the Jelly Spring picker, the starter roster, park visitors or any generator (no park colour matches either palette); they only spawn through `-NewGame bob,tiger`, `-SetRoster berry` or `-ForceSpecies tiger` (each flag takes either name). The marks are shader paint on the egg in the body's rest space (`Melon/TigerMarks.h`, `Melon/BerryMarks.h`; body modes 61 / 62 and 71 / 72; dispatched on the tone number in `Shaders.metal`, `GfxBodyFast.metal`, `BathShaders.metal` and `GfxJersey.metal`; looks in `Features/TigerLook.swift`, `Features/BerryLook.swift`). The mode is keyed on the palette's exact flesh value (`BlueBelly.mode`), so a colour variant of either would lose its marks (no variant exists for them). In the room the renderer draws the walking arm capsules and the foot beans again as mode 62 / 72 (the plain body colour), so no stripe or seed lands on a limb piece.

Mark numbers (rest space, body units; refitted 2026-11-16 through the real capture camera and the body's standing lean of ~15.5 degrees, so a mark that looks level in a picture slopes in rest space). Tiger: the crown is one upright lens (centre y 1.1735, half length 0.09, half width 0.061) and two lenses leaning in at 45 degrees (centres x +/-0.17, y 1.2085, half length 0.0845, half width 0.0345), on the front only; cheek stripes at y 0.944 and y 0.746 (half thickness 0.0544 and 0.0572, sloping -0.17 and -0.18 per radian toward the face; second pass the same day: each stripe fitted on its own to the drawn thickness and gap); back bands at y 1.289, 1.165 and 0.9842 on the spine (half thickness 0.0247, 0.038, 0.0465; the tips 0.0345, 0.075, 0.0885 lower; reaching 71, 66 and 55 degrees round from the spine); the rust is the shaded body colour times (0.607, 0.253, 0.108); the stripes stop at the rest arm's crease. Berry: five rows of fifteen seeds at y 0.970, 0.813, 0.656, 0.514 and 0.397 (some rows shifted by half a seed), each seed an upright oval 0.030 wide and 0.038 tall, cream (0.973, 0.831, 0.521); a seed is drawn whole or not at all, none on the face (the front, |x| < 0.43, the three upper rows) and none on or next to the arm lobes; the leaf is a cap, solid above y 1.335, hanging in six lobes, lower at the face than at the back (a notch under the stem at y 1.235, front tips at 26.25 degrees from the face at y 1.057 on the +x side and 1.113 on the other, side tips at 77.38 degrees at y 1.205, back tips at 134.75 degrees at y 1.2775, notches at y 1.2675, 1.3213 and 1.330 at the back centre), green (0.296, 0.737, 0.212): it ends well above the eyes (y 0.82) and never reaches the face or the mouth. Under a hat the leaf is covered like any other body colour (it is paint on the crown, not a piece).

Sleep masks: teal on the Tiger, leaf green on the Berry (`EyeMaskModel.palette`). Widget / Shortcuts colour keys: "tiger" (Orange), "berry" (Pink). Still to do before either is offered (the adoption round): its own voice set, favourite food and jar profile (`JellyTraits`), name ideas, the species card, the widget face, and the spoken word "berry", which the voice commands already use for food.

### Lineup characters (look phase, 2026-11-18; NOT offered anywhere)

Characters 9...26 from the "Jelmiko Lineup" board (`JellyRoster.knownCount` = 27): 9 Marble, 10 Gold, 11 Silver, 12 Opal, 13 Moo, 14 Cocoa, 15 Blush, 16 Sunset, 17 Ruby, 18 Midnight, 19 Cotton Candy, 20 Ocean, 21 Lemon-Lime, 22 Lagoon, 23 Emerald, 24 Sapphire, 25 Amethyst, 26 Bronze (`JellyRoster.marbleID` ... `bronzeID`). All are the plain body (`JellyFeature.none`).

- **Gradient family (real look)**: Sunset 16, Cotton Candy 19, Ocean 20, Lemon-Lime 21, Lagoon 22. The body colour changes with its height in three stops (bottom colour below `tLo`, the middle stop = the palette's flesh at `tMid`, top colour above `tHi`; t = 0 at the feet, 1 at the crown, in the body's rest space). Body modes 81...85, painted by `gradientPaint` in `Melon/GradientMarks.h` (matte, bath and jersey body shaders); the stops live in `Features/GradientLook.swift` and are mirrored in the header (the two must match). One draw: a foot or limb piece takes the colour of its own height (the renders will show whether that holds).
- **Opal 12 (look done, content ready, offered nowhere until the Jelly Spring wiring)**: ONE cyclic plane wave of colour through the rest body (pink, peach, mint, sky, lilac; phase = 1.40 * dot(Q, n) + 0.025), body mode 86 (tone 8, shape mode 6), `gradientPaint`'s bm 6 branch in `Melon/GradientMarks.h`, mirrored in `GradientLook.Opal`. No sparkles. Content: a `SpeciesInfo` page (not in `special` / `order` / `pages`), jars [72, 68, 90, 50, 38], loves the Ice pop (`popsicle`), its own lilac sleep mask (mask palette 9, `EyeMaskModel.maskIndex`). Voice: a separate commit (it has its own). Tests: OpalSpeciesTests, OpalCaptureTests (PANDA_DIR).
- **Placeholders**: the other 12 are plain bodies in the drawing's base colour, no marks (`Features/LineupLook.swift`, body mode 0); each family replaces its entries with its real look in a later commit.
- **Offered nowhere**: not in the intro, the Jelly Spring, the starter roster, the park, rares / mutations or any generator; they spawn only through `-NewGame bob,sunset`, `-SetRoster ocean` or `-ForceSpecies lagoon` (a name with a space, "cotton candy", works in `-SetRoster` too).
- **Phase B (before any is offered)**: `JellyRoster.previewID(species:slot:)` and `species()` now encode the species in TWO decimal digits (`previewBase + slot * 100 + species`), so every species has picker previews (PreviewIDTests). The sleep masks (`EyeMaskModel.paletteCount` = 10: 0...8 + Opal's own) wrap by `maskIndex`, so ids 9...26 except Opal wear the mask of id % 9. Also still to do: voices, favourite food and jar profile, name ideas, species cards, widget faces (Opal: all done except the voice).

Code: starters in `JellyRoster.feature`; park visitors, guests and volleyball opponents derive it from colour via `ParkColour.speciesFeature` (Park/ParkModels.swift).

## Species names and lore (2026-10-26)

World: Jelmiko are baby jellies from Jelly Isle, the little floating island in the sky. Every morning, a few of the dewdrops that gather in the Jelly Spring at the middle of the island jiggle awake as Jelmiko. Every Jelmiko needs someone to take care of it; look after them and they grow, learning tricks, making friends and competing around town. Each one takes after the first colour of sky it ever saw.

Shown in the species picker (`BobV1/Start/AdoptionCenter.swift`, content in `BobV1/Start/SpeciesInfo.swift`), in the order blue, yellow, purple, green. The default name is the character's name (Bob / Pip / Lavender / Moss); the player can change it when adopting. Signature features follow the rule above.

| Species | Colour (character) | Epithet | Signature | Best at | Loves |
|---|---|---|---|---|---|
| **Blueberry** | Blue (0, default name Bob) | The unbothered one | Side-eye (no body feature) | Cool | Sushi roll |
| **Lemon Drop** | Yellow (1, Pip) | The sunny one | Tail wag (pointed tail + orange spikes) | Sporty | Donut |
| **Taro** | Purple (3, Lavender) | The dreamy one | Little wings | Sparkly | Bedtime cookie |
| **Matcha** | Green (2, Moss) | The sleepy one | Two jiggly antennas | Sweet | Onigiri |

- **Blueberry:** "Cool as a cucumber. Acts like they don't care, then follows you everywhere." Lore: Woke up in a rain puddle at dusk, under a blue-grey sky. Blueberries take life slow and steady. Nothing rattles them, but they always sit a little closer to their favourite person. Starting jars: Cute 50, Sweet 45, Sparkly 30, Cool 85, Sporty 55.
- **Lemon Drop:** "Sunshine on legs. First one up, last one to nap, and it wags that spiky tail at everyone." Lore: Woke up inside a sunbeam. The little orange spikes down its back are sun-sparks that cooled off and went soft. Lemon Drops can't sit still: zooming, bouncing and chasing are their love language. Jars: Cute 58, Sweet 60, Sparkly 46, Cool 28, Sporty 85.
- **Taro:** "Head in the clouds, and nearly the rest of it too. Flaps, floats, dances and nuzzles." Lore: Woke up in the very last drop of twilight, just as the first stars came out. That's why Taros can almost fly: their little wings lift them for a moment or two, and they always land smiling. Jars: Cute 70, Sweet 55, Sparkly 84, Cool 40, Sporty 45.
- **Matcha:** "Calm and cosy. Loves a long sit, a big stretch and a look out the window. Never far from a nap." Lore: Woke up under a tea bush in the shade. Two little sprouts grew on its head that very morning and have jiggled along ever since. Matchas say the antennas tell them when it's nap time. It is always nap time. Jars: Cute 62, Sweet 82, Sparkly 40, Cool 50, Sporty 30.

### Jelly Isle story (2026-10-27)

This reframes why adopting costs money. Gameplay, prices, balances and save logic are unchanged; only the words, the opening's ending, the money's name and icon, and the adoption screen's wording changed.

- **You live on Jelly Isle.** It is a little floating *town* (the "Where to?" island map, with Home in the middle). The player has **just moved in**.
- **The Jelly Spring is in the middle of town.** Dewdrops gather there every morning, and a few of them jiggle awake as Jelmiko (no trigger needed). A **Spring Keeper** (never on screen, only mentioned in text) looks after newly woken Jelmiko until they find a home.
- **The first Jelmiko is the Spring's welcome gift** for its newest neighbour. That is why the first pick is free.
- **Adopting later costs an adoption fee in JellyCoins, like a rescue shelter:** the fee helps the Spring care for the Jelmiko still waiting.
- **JellyCoins are the money of Jelly Isle** (code name still `DropsWallet`, saved key `BlobDrops.v1`, so balances carry over; "Drops" no longer means money anywhere user-facing, and the dewdrops are only dewdrops). They are earned by winning races, the Jelly Show and volleyball, and by caring for your Jelmiko, and spent at the shops, the café, the spa and the Spring (the adoption fee). The icon is a gold coin with a stamped "JC" (`BobV1/Store/JellyCoinIcon.swift`).
- **Jelmiko need someone to take care of them,** and they grow by being looked after: learning tricks, making friends and competing around town (Jelly Circuit, Jelly Show, Jelly Volleyball). "Grow" means skills, bond and stats (the trait jars fill up); Jelmiko stay one size.

Where it shows up:
- The opening story (`BobV1/Start/OpeningStory.swift`, plays on a new game and from Settings > Watch the opening): "High above the clouds... floats a little town called Jelly Isle. You've just moved in! In the middle of town is the Jelly Spring. Every morning, a few of its dewdrops jiggle awake... as Jelmiko! Every Jelmiko needs someone to take care of them. Look after them, and they'll grow: learning tricks, making friends, and competing around town in races, shows and more. The Spring has a welcome gift for its newest neighbour. Which one will you take home?" (A race-flag, a star-ribbon and a volleyball badge pop in under the care caption.)
- A "First day home" beat after the first Jelmiko is chosen and named (`BobV1/Start/FirstDayHome.swift`): a cozy room with moving boxes, "Welcome home, <name>!" then "Take good care of them, earn JellyCoins around town, and one day you can adopt another friend from the Spring." Settings > Watch the opening shows it too, with the player's first Jelmiko.
- The adoption screen is now called the **Jelly Spring** (Town tile and the picker's overline "THE JELLY SPRING"). First pick: overline "THE SPRING'S WELCOME GIFT", button "Choose <Species>". Later: "Every adoption helps the Spring care for the Jelmiko still waiting.", button "Adopt for [coin] <price>", disabled states "Already home" / "Need N more JellyCoins". Code names (`AdoptionCenter`, `StartFlow.openAdoption`) are unchanged.
- Every spend plays a bright register "ka-ching" (`purchase_1/2`, `SFX.purchase`, played from `DropsWallet.spend`) with a light haptic; earning plays the lighter coin clinks (`coin_1...3`).

**Naming (2026-10-16, updated 2026-10-20):** the app is called **Jelmiko**, and that is the species name: Jelmiko are "baby jellies". There is one size and no growth stages. "Blob" in these docs and the code is the old working name.

**2026-10-20: one size, called Jelmiko; no growth stages.**

Every species has one **signature silhouette feature**, so you can tell it apart even as a shadow. Each individual Blob in the kennel varies that feature (size, count, curl, etc.) along with shade, size, marking and personality.

**Every Blob shares one LOCKED base body.** See [BaseBody.md](BaseBody.md). Breeds only add a feature and colour on top of it.

**Colour note (2026-10-16):** the game's Bob is now **Baby blue** (existing palette) instead of blush pink, because pink read too close to Kirby. Starter colours are blue, yellow, green and purple; green and purple are still to be added as new pastel palettes. The species colours in the table below are the older kennel concept and are not what the game renders.

## The Jelmiko in the game (2026-10-21)

Four characters exist, all on Bob's locked body (`JellyRoster`): **Bob** (baby blue, no feature), **Pip** (yellow, gummy spines), **Moss** (green, two jiggly antennas), **Lavender** (pastel lavender, wings + flap-hop). At most **three** live in the room at once (`JellyRoster.maxCount = 3`). The room is a *roster*: an ordered list of characters saved under `BlobRoster.v1`; everything in the game indexes by slot (0...2) and asks the roster which character sits there. Saved needs / dirt / words / stats / perks stay with the character (Bob on the legacy keys, the others on `.jelly<id>` keys), so a Jelmiko can leave and return without losing anything.

- A fresh install starts with **Bob, Pip and Moss** (the roster before the characters round), with their features attached.
- Developer launch argument `-SetRoster pip,moss,lavender` replaces the saved roster with exactly those (in that order), keeping each one's saved data and initialising a newcomer fresh; it persists and is idempotent, so it is safe to leave in or drop. `-BlobCount 1|2|3` still cuts the roster for captures.

## Adoption (planned, not built)

How the roster is meant to fill once there is a start-of-game flow. Nothing of this exists in code yet; the roster machinery above is what it will drive.

- **Max 3 at a time.** The room, the dining places, the race lanes and the widget are all sized for three.
- **New players start with only Bob (blue).** Pip, Moss and Lavender are met in the game (rivals on the Jelly Circuit, entrants in the Jelly Show) before they can be adopted.
- **Earn Drops in competitions to adopt Pip, Moss and Lavender.** Drops are earn-only (no purchase). Adoption is bought like a trick page, from the store or an "Adopt" card on the roster.
- **Prices: 600 JellyCoins** flat for every adoption after the first (+300 for a rare Jelly Spring colour, so at most 900; the first Jelmiko is free). Rationale: a race pays 250–1500 for first place and the show pays the same, so 500 is about two Puddle wins, well above the dearest trick page (55) and the biggest decor piece (90), so a new Jelmiko feels like the biggest thing you can earn without becoming a grind. Escalating prices let the roster fill over weeks rather than one evening and keep the third adoption as a long-term goal. The order is the player's choice; Lavender need not be last.
- When the third Jelmiko is adopted the room is full; swapping or re-homing is out of scope for now (one roster, no outings).

## Shipping in v1

| Species | Colour | Signature feature | Per-individual variation |
|---|---|---|---|
| **Berry** | Pastel berry-pink (#F2B6CC) | None (the classic Blob) | Shade, marking, size, personality |
| **Mint** | Pastel mint (#BDEBDD) | Soft gummy spikes down the centre of the head and back | Spike size (0.8–1.25×), 5–7 spikes, spacing |
| **Honey** | Pastel honey/butter (#FBE0A0) | Springy curly antenna with a round bobble on top | Length/bobble size, 1–2 antennae, curl direction/tightness |

All Blobs use pastel colours in the matte soft-vinyl finish; no neon/saturated jelly (user, 2026-10-14).

Shared markings: none, spot on head, star on head, heart on cheek, freckles, spot on back, white belly.

## Future species (backlog)

| Species | Colour | Signature feature | Variation ideas |
|---|---|---|---|
| Cocoa | Brown | Small rounded bear ears | Ear size, one floppy ear |
| Lemon | Yellow | Seedling leaf sprout on top | 1–3 leaves, leaf size |
| Grape | Purple | Cluster of little jelly bubbles on the head | Bubble count and size |
| Sky | Pale blue | Cloud-puff tail | Puff size |
| Peach | Orange-pink | Soft dimple crease down the middle | Crease depth, fuzzy freckles |
| Lime | Green | Frog-style mouth line and bumpy cheeks | Cheek size |
| Cotton | White | Floppy bunny ears | Length, one up / one down |
| Plum | Deep purple | Tiny bat wings that flap on hops | Wing size |
| Mango | Orange | Pointy mohawk fin | Fin height |
| Bubblegum | Light pink | Blows a bubble when happy | Bubble size |
| Ember | Red-orange | Little flame flicker on the head | Flame height |
| Frost | Icy, extra see-through | Crystal shards on the back | Shard count |

Favourites for the next batch: **Cocoa, Grape, Cotton**.

## Special editions (in-app purchase, later)

Premium variants with special materials, sold separately from the normal kennel. Ideas:

- **Glitter**: suspended sparkle flakes inside the jelly that catch the light.
- (More to be decided: e.g. holographic/iridescent, glow-in-the-dark, galaxy swirl.)

Not in v1. When built, a special edition should be a material/finish layered on an existing species (e.g. Glitter Berry), not a new body.

## 1.0 updates (2026-10-25)
- **Pip:** spikes are smaller by default (60% height). Enclosing hats go over them and cover them; perch items show them. Signature (approved, "pro8"): a pointed body-mesh tail plus 7 rounded orange spikes down the back flowing onto the tail, none on the head; enclosing hats cover the spikes. (Enum case `JellyFeature.spines`.)
- **Moss:** the antennas are never tucked: they poke through every hat; under a tall hat (top hat, chef, witch ...) the roots are raised onto the hat's surface (AntennaFit). The Honeybee antennae and Bunny-ear headbands were retired from the game on 2026-11-14 (old saves are refunded once).
- **Lavender:** wings fold rather than vanish under worn items, with periodic flap bursts and short flights.
- Features are never hidden outright by wearables.

## Pick one of three (Adoption Center)

Species page -> "Pick your <species>" -> three Jelmiko of that species side by side -> name -> bring home (the free first gift and the Jelly Spring alike).
Code: `BobV1/Jelly/JellyTraits.swift`. The three are a pure function of (species, day, classic, owned): three distinct personalities, jars = species profile + personality tilt + seeded +-3 (15...98),
a favourite snack (store food), and a slight colour shade (classic / Soft or Deep / today's Spring colour; specials and the first gift: classic for all three).

| Personality | Jar tilt (Cute, Sweet, Sparkly, Cool, Sporty) | Snacks |
|---|---|---|
| Bouncy | 0, -4, 0, -8, +14 | donut, fries, taco |
| Cuddly | +10, +8, 0, -8, -8 | cookie, cupcake, donut |
| Curious | 0, -4, +10, +6, -8 | dumplings, sushi, sandwich |
| Sleepy | +2, +12, -4, +2, -14 | cookie, popsicle, onigiri |
| Giggly | +8, +2, +10, -10, 0 | cupcake, pancakestack, minipizza |
| Brave | -8, -8, -2, +12, +12 | cheeseburger, taco, cinnamonroll |
| Gentle | +4, +12, +2, -2, -14 | onigiri, fruitskewer, popsicle |
| Cheeky | -4, -10, +8, +10, +4 | nuggets, fries, cakeslice |

Starting stats follow the jars (`StatTuning.seed`): each condition stat = jar/100 x 0.25 (half of it is an innate floor it never decays below), waddle = 0.30 + 0.35 x (0.6 sporty + 0.25 cool + 0.15 sparkly)/100,
focus = 0.35 + 0.35 x (0.5 cool + 0.3 sweet + 0.2 cute)/100. Seeded lazily the first time the Jelmiko's stats are built, from the per-instance `JellyTraits.v1` record (survives `resetCharacterState`).
Preview scratch ids: `1000 + slot*10 + species`. Capture flags (simulator): `-PickerStep species|pick|name -PickerCandidate 0...2`.
