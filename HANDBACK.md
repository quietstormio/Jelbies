# names-r1 handback
Base f3388740 (phone-next-r8), branch names-r1. Sha: see `git log -1` (commit message "Rename species / looks / rare colours (display text only)").

## Changed (old -> new)
- BobV1/Start/SpeciesInfo.swift: name + lore + signature: Blueberry->Blue (lore "Blueberries"->"Blues"), Moo->Moomoo ("Moos"->"Moomoos"), Blush->Rosie, Cotton Candy->Sugar Cloud, Gold->Goldie ("Golds"->"Goldies"), Midnight->Stargazer ("Midnights"->"Stargazers"), Lemon-Lime->Fizzy Pop, Emerald->Clover (signature "Emerald glow"->"Clover glow"), Amethyst->Daydream ("Amethyst glow"->"Daydream glow"), Bronze->Penny ("Bronze shine"->"Penny shine"; "Bronzes"->"Pennies"). Sapphire look unchanged.
- BobV1/Jelly/JellyRoster.swift: `baseNames` (default pet name / voice name of each species) same renames; new `legacyBaseNames` (old names) and `characterID(named:)` also accepts them.
- BobV1/Voice/VoiceNames.swift: JellyNameRoster.all adds the old name (joined, e.g. "cottoncandy") as variant + near miss so the old names still call the pet.
- BobV1/Jelly/JellyVariants.swift: new `displayTitle` (Sapphire->Deep Sea, Amber->Honey, Emerald->Jade, Amethyst->Violet). Saved `title` unchanged (it is Codable in saves, drives spike tint, SkinAbout keys, park exclusion).
- BobV1/Start/AdoptionCenter.swift: rare colour chip shows `displayTitle`; header comment Blueberry->Blue.
- BobV1/Start/OpeningStory.swift: intro names "Blueberry"->"Blue".
- BobV1/Jelly/NameIdeas.swift: first idea of each renamed species is the new name; old name kept as 2nd idea (or swapped with the duplicate); lists kept at 12 (13/15/18 trimmed last item).
- BobV1/Story/StoryDev.swift: dev sheet kind labels.
- Tests: LineupLooksSpeciesTests, FinishLookTests, CowLookTests (names); JellyVariantTests (+2 tests: rare display names / saved titles; species names + old names still resolve by roster and voice).

## Tests (Release + testability, own iOS 27.2 sim, deleted afterwards)
152 XCTest + 10 swift-testing run over: JellyVariant, CowLook, FinishLook, LineupLooksSpecies, Lineup, OpalSpring/Species/Voice, SkinAbout, SetRoster, Store, VoiceName*(Menu/All/Roster/Verb), VoiceIntent, AmberSpikeTint, ProfileEntry/Stable, StoryTemplates, Teddy/Panda/TigerBerry species.
Result: 6 failures, none touch names: LineupTests (3 walking-path tests: cross90, overtake, tray side place) and TeddySpeciesTests.testHatRule (pom hidden under beanie/bandana). I did NOT run them on the base sha to confirm they were already red (LineupTests was only picked up by my name filter; it is movement/geometry). All name-related suites pass.
check-date-ops.sh on the built simulator BobV1.app: OK.

## Collisions / not changed
- "Blue": JelbieEntity.swift:24 colour label "Blue" for species 0 (an Intents/Shortcuts colour word, not a name; left). NameIdeas list 24 (Sapphire) has "Blue" as an idea chip; species 0's default pet name is still "Bob".
- "Violet" (rare colour of Taro) is also a name idea for Taro (list 3) and for Daydream (25), and shows as the rare-colour chip; not a default name. "Honey": name idea in lists 1, 4, 10; "Rosie": list 15 and 17 (Ruby); "Clover": name idea in lists 2, 13. None is a default pet name except Rosie/Clover (new species default names) so a second Rosie becomes "Rosie 2" as before.
- Rare-colour descriptive sentences in SkinAbout (e.g. "Rich sapphire blue, a rare jewel tone.") left: they describe the colour and a colour-word test validates them; the chip beside them says Deep Sea etc. Lineup look sentences ("Deep emerald green", "Shiny bronze") likewise left.
- Left unchanged on purpose: JelbieEntity/WidgetBridge lowercase species keys ("gold", "moo", "blush", "cottoncandy" ...; internal widget ids), enum cases (mooID, blushID ...), asset names, save keys, code comments, and test fixtures that use free-form kindName strings ("Blush", "Moo") in story tests.
- Pets already saved with a typed/default name like "Moo" keep that name (saved names win); only fresh defaults use the new names.
- Palette(name: baseNames[id]) in the Look files now carries the new name; nothing persists or switches on it (grepped).
