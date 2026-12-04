//
//  SpeciesInfo.swift
//  The words and numbers behind the species picker (Adoption Center): species names, epithets, about lines, the starting trait jars and the
//  moves each species shows off. Content as decided 2026-10-26 (docs/Species.md). Characters: 0 Bob (blue), 1 Pip (yellow), 2 Moss (green),
//  3 Lavender (purple); the picker order is blue, yellow, purple, green, then the specials Teddy (4), Pearl (5), Panda (6), Opal (12) when adopting more.
//

import SwiftUI

/// What a Moves-tab play button (or an idle emote) makes the stage's Jelbie do. Existing moves only.
enum StageMove: Equatable {
    case idle(IdleKind)      // a commanded idle move (look, roll, tail spin, stretch, sway, flap-hop...)
    case hop                 // the jump for joy
    case blink
    case face(FaceKind)
}

struct SpeciesMoveInfo: Identifiable {
    let id = UUID()
    let title: String, subtitle: String, icon: String
    let move: StageMove
}

struct SpeciesInfo {
    let character: Int
    let name: String, epithet: String, signature: String, signatureIcon: String
    let lore: String
    let bestAt: String, bestAtKey: ConditionKey
    let loves: String
    /// Starting jars in the order Cute, Sweet, Sparkly, Cool, Sporty.
    let traits: [Int]
    let moves: [SpeciesMoveInfo]
    /// What the Jelbie does now and then while the player reads (gentle, in place).
    let emotes: [StageMove]
    /// The Spring page's paragraph for this look in its own classic colour: SkinAbout is the one source (the Profile uses it too, with the Jelmiko's real colour variant).
    var about: String { SkinAbout.text(look: character, variant: nil) }
    var defaultName: String { JellyRoster.baseNames[character] }

    /// Picker order (blue, yellow, purple, green), as character ids.
    static let order = [0, 1, 3, 2]
    /// THE ONE LAUNCH LIST (economy-r1, 1.0 "only a few special looks at first"): the species ids the Jelly Spring sells. Add an id here to release a held-back look in an update.
    /// 1.0: Teddy 4, Pearl 5, Panda 6, Opal 12, Moo 13, Gold 10, Midnight 18, Cotton Candy 19. Held back: Marble 9, Silver 11, Cocoa 14, Blush 15, Sunset 16, Ruby 17, Ocean 20, Lemon-Lime 21,
    /// Lagoon 22, Emerald 23, Sapphire 24, Amethyst 25, Bronze 26. (Tiger 7 and Berry 8 are never for sale.) A save that already owns a held-back look keeps it: only the SALE list is cut.
    /// The eight that have a StoreKit product (a cash price beside the coins): Teddy, Pearl, Panda, Opal, Moo, Gold, Midnight, Cotton Candy.
    static let storeSpecials: Set<Int> = [4, 5, 6, 12, 13, 10, 18, 19]
    /// Back to the launch eight (12-02). To release held-back looks in an update, add their ids (e.g. `storeSpecials.union([9, 11])`): the page dots lay themselves out in one or two rows (AdoptionCenter.dotRows).
    /// Capture aid (simulator / dev builds only, `-SpringAllSpecials 1`): every look that could be sold is a Spring page, so the held-back species' moves can be filmed from the Special Moves tab.
    static let captureAll: Bool = DevArgs.enabled && UserDefaults.standard.integer(forKey: "SpringAllSpecials") != 0
    static var launchSpecials: Set<Int> { captureAll || TestAllSpecies.enabled ? Set(allSpecialCandidates) : storeSpecials.union([JellyRoster.tigerID]) }          // (Tiger 7: coins only, no StoreKit product: AdoptionPrice base tier 2,000)
    /// Every look that could be sold, in page order; `special` is this list cut to `launchSpecials`.
    static var allSpecialCandidates: [Int] { [JellyRoster.teddyID, JellyRoster.pearlID, JellyRoster.pandaID, JellyRoster.tigerID, JellyRoster.opalID] + cowIDs + gradientIDs + lineupRestIDs + (captureAll || TestAllSpecies.enabled ? [JellyRoster.berryID] : []) }
    /// The special species sold in the Jelly Spring for JellyCoins (never the free first gift), in page order: `allSpecialCandidates` that are in `launchSpecials` (AdoptionPrice.special).
    static var special: [Int] {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "SpringAllLooks") { return allSpecialCandidates }          // capture aid (simulator only): every look on a page, to see the two-row dots
        #endif
        return allSpecialCandidates.filter { launchSpecials.contains($0) }
    }
    static let cowIDs = [JellyRoster.mooID, JellyRoster.cocoaID, JellyRoster.blushID]
    static let lineupRestIDs = [JellyRoster.marbleID, JellyRoster.goldID, JellyRoster.silverID, JellyRoster.rubyID, JellyRoster.midnightID,
                                JellyRoster.lemonLimeID, JellyRoster.emeraldID, JellyRoster.sapphireID, JellyRoster.amethystID, JellyRoster.bronzeID]
    static let gradientIDs = [JellyRoster.sunsetID, JellyRoster.cottonCandyID, JellyRoster.oceanID, JellyRoster.lagoonID]
    /// The picker pages: the four starters, then (when adopting more, not the free first gift) the four specials.
    static func pages(includingSpecial: Bool) -> [Int] { includingSpecial ? order + special : order }
    var isSpecial: Bool { Self.special.contains(character) }
    static func of(_ character: Int) -> SpeciesInfo { all.first { $0.character == character } ?? all[0] }

    static let jarNames = ["Cute", "Sweet", "Sparkly", "Cool", "Sporty"]
    /// Jar index (Cute, Sweet, Sparkly, Cool, Sporty) -> the game's condition stat.
    static let jarKeys: [ConditionKey] = [.cute, .sweet, .sparkle, .cool, .sporty]

    static let all: [SpeciesInfo] = [
        SpeciesInfo(character: 0, name: "Blue", epithet: "The unbothered one",
                    signature: "Blue flash", signatureIcon: "drop.fill",
                    lore: "Woke up in a rain puddle at dusk, under a blue-grey sky. Blues take life slow and steady. Nothing rattles them, but they always sit a little closer to their favourite person.",
                    bestAt: "Cool", bestAtKey: .cool, loves: "Sushi", traits: [50, 45, 30, 85, 55],
                    moves: [SpeciesMoveInfo(title: "Blue flash", subtitle: "Signature move", icon: "drop.fill", move: .idle(.blueFlash)),
                            SpeciesMoveInfo(title: "Side-eye", subtitle: "Slow and unbothered", icon: "eye.fill", move: .idle(.look)),
                            SpeciesMoveInfo(title: "Shrug-hop", subtitle: "A lazy little hop", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.blueFlash), .blink, .idle(.look), .hop, .face(.focused), .blink]),
        SpeciesInfo(character: 1, name: "Lemon Drop", epithet: "The sunny one",
                    signature: "Tail wag", signatureIcon: "sun.max.fill",
                    lore: "Woke up inside a sunbeam. The little orange spikes down its back are sun-sparks that cooled off and went soft. Lemon Drops can't sit still: zooming, bouncing and chasing are their love language.",
                    bestAt: "Sporty", bestAtKey: .sporty, loves: "Donut", traits: [58, 60, 46, 28, 85],
                    moves: [SpeciesMoveInfo(title: "Tail wag", subtitle: "Signature move", icon: "sun.max.fill", move: .idle(.tailWag)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.bounce), .hop, .face(.excited), .idle(.tailWag), .hop]),
        SpeciesInfo(character: 3, name: "Taro", epithet: "The dreamy one",
                    signature: "Little wings", signatureIcon: "bird.fill",
                    lore: "Woke up in the very last drop of twilight, just as the first stars came out. That's why Taros can almost fly: their little wings lift them for a moment or two, and they always land smiling.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Cookie", traits: [70, 55, 84, 40, 45],
                    moves: [SpeciesMoveInfo(title: "Flutter hop", subtitle: "Signature move", icon: "bird.fill", move: .idle(.flapHop)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.flapHop), .face(.hopeful), .idle(.flapHop), .blink, .idle(.sway)]),
        SpeciesInfo(character: 2, name: "Matcha", epithet: "The sleepy one",
                    signature: "Antennas", signatureIcon: "camera.macro",
                    lore: "Woke up under a tea bush in the shade. Two little sprouts grew on its head that very morning and have jiggled along ever since. Matchas say the antennas tell them when it's nap time. It is always nap time.",
                    bestAt: "Sweet", bestAtKey: .sweet, loves: "Onigiri", traits: [62, 82, 40, 50, 30],
                    moves: [SpeciesMoveInfo(title: "Antenna shake", subtitle: "Signature move", icon: "camera.macro", move: .idle(.antennaShake)),
                            SpeciesMoveInfo(title: "Hover", subtitle: "Lifts off for a moment", icon: "sparkles", move: .idle(.alienHover)),
                            SpeciesMoveInfo(title: "Sleepy sway", subtitle: "When it's nap time", icon: "moon.zzz.fill", move: .idle(.sway))],
                    emotes: [.idle(.antennaShake), .face(.sleepy), .blink, .idle(.stretch), .idle(.sway), .blink]),
        SpeciesInfo(character: JellyRoster.teddyID, name: "Teddy", epithet: "The cuddly one",
                    signature: "Bear ears", signatureIcon: "heart.fill",
                    lore: "Woke up in a pile of warm blankets. Teddies are always ready for a cuddle, and they hum when they are happy.",
                    bestAt: "Cute", bestAtKey: .cute, loves: "Cookie", traits: [88, 75, 40, 35, 40],
                    moves: [SpeciesMoveInfo(title: "Roar", subtitle: "Signature move", icon: "pawprint.fill", move: .idle(.roar)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.sway), .blink, .idle(.roar), .hop, .face(.hopeful), .blink]),
        SpeciesInfo(character: JellyRoster.pearlID, name: "Pearl", epithet: "The shimmery one",
                    signature: "Pearly wings", signatureIcon: "bird.fill",
                    lore: "Woke up inside a seashell at moonrise. Pearls glow a little in the dark, and their wings lift them for a happy flutter.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Onigiri", traits: [65, 60, 90, 45, 35],
                    moves: [SpeciesMoveInfo(title: "Pearly wings", subtitle: "Signature move", icon: "bird.fill", move: .idle(.pearlyWings)),
                            SpeciesMoveInfo(title: "Flutter hop", subtitle: "A fluttery little hop", icon: "bird.fill", move: .idle(.flapHop)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.pearlyWings), .face(.hopeful), .idle(.flapHop), .blink, .idle(.pearlyWings)]),
        SpeciesInfo(character: JellyRoster.pandaID, name: "Panda", epithet: "The silly one",
                    signature: "Silly jiggle", signatureIcon: "face.smiling.fill",
                    lore: "Woke up in a bamboo grove, and has been snacking and giggling ever since. Pandas always find a sunny spot for a nap.",
                    bestAt: "Sweet", bestAtKey: .sweet, loves: "Donut", traits: [70, 80, 35, 40, 55],
                    moves: [SpeciesMoveInfo(title: "Roar", subtitle: "Signature move", icon: "pawprint.fill", move: .idle(.roar)),
                            SpeciesMoveInfo(title: "Stretch", subtitle: "A big lazy stretch", icon: "figure.arms.open", move: .idle(.stretch)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.stretch), .blink, .idle(.roar), .hop, .face(.excited), .idle(.sway)]),
        // Tiger (7): a coins-only special (2,000, no StoreKit product), the third of the Roar family with its own tiger bubble. Berry (8): held back (never for sale), ready for release.
        SpeciesInfo(character: JellyRoster.tigerID, name: "Tiger", epithet: "The brave one",
                    signature: "Tiger roar", signatureIcon: "pawprint.fill",
                    lore: "Woke up in warm tall grass at golden hour, with a stripe painted on for every brave thing it would ever do. Tigers practise their roar on the wind, and are very proud of it.",
                    bestAt: "Sporty", bestAtKey: .sporty, loves: "Sushi", traits: [60, 52, 44, 72, 86],
                    moves: [SpeciesMoveInfo(title: "Tiger roar", subtitle: "Signature move", icon: "pawprint.fill", move: .idle(.roar)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.sway), .blink, .idle(.roar), .hop, .face(.focused), .blink]),
        SpeciesInfo(character: JellyRoster.berryID, name: "Berry", epithet: "The sweet one",
                    signature: "Berry bloom", signatureIcon: "leaf.fill",
                    lore: "Woke up on a strawberry vine just as the first blossom opened. The little green leaf on top springs about whenever Berry is happy, and a seed or two pops off now and then.",
                    bestAt: "Cute", bestAtKey: .cute, loves: "Donut", traits: [86, 78, 56, 32, 44],
                    moves: [SpeciesMoveInfo(title: "Berry bloom", subtitle: "Signature move", icon: "leaf.fill", move: .idle(.berryBloom)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.berryBloom), .face(.hopeful), .blink, .idle(.sway), .hop]),
        // Opal (12): a special, sold in the Jelly Spring like Teddy / Pearl / Panda (`special`, so `pages`); never a starter.
        SpeciesInfo(character: JellyRoster.opalID, name: "Opal", epithet: "The rainbow one",
                    signature: "Rainbow glow", signatureIcon: "rainbow",
                    lore: "Woke up inside a soap bubble at sunrise, just as the light turned every colour at once. Opals keep a little of that rainbow wherever they go.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Ice pop", traits: [72, 68, 90, 50, 38],
                    moves: [SpeciesMoveInfo(title: "Rainbow glow", subtitle: "Signature move", icon: "rainbow", move: .idle(.rainbowGlow)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.rainbowGlow), .face(.excited), .blink, .idle(.sway), .hop]),
        // The seven new Spring looks (2026-11-21): cows Moo / Cocoa / Blush (sold only if listed in `launchSpecials`) and the gradients Sunset / Cotton Candy / Ocean / Lagoon.
        // Specials like Opal: never a starter, a classic colour only, a voice set borrowed from Panda's (every id >= 7), Opal's price.
        SpeciesInfo(character: JellyRoster.mooID, name: "Moomoo", epithet: "The patchy one",
                    signature: "Patchy jiggle", signatureIcon: "pawprint.fill",
                    lore: "Woke up in a meadow at milking time, with every patch landing somewhere new. No two Moomoos are spotted the same.",
                    bestAt: "Sweet", bestAtKey: .sweet, loves: "Donut", traits: [74, 82, 38, 36, 50],
                    moves: [SpeciesMoveInfo(title: "Patchy jiggle", subtitle: "Signature move", icon: "pawprint.fill", move: .idle(.puddingJiggle)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.puddingJiggle), .blink, .hop, .face(.hopeful), .blink]),
        SpeciesInfo(character: JellyRoster.cocoaID, name: "Cocoa", epithet: "The cosy one",
                    signature: "Cosy snuggle", signatureIcon: "cup.and.saucer.fill",
                    lore: "Woke up beside a mug of hot chocolate on the first cold morning. Cocoas smell faintly of toast.",
                    bestAt: "Sweet", bestAtKey: .sweet, loves: "Cookie", traits: [72, 84, 34, 40, 44],
                    moves: [SpeciesMoveInfo(title: "Cosy snuggle", subtitle: "Signature move", icon: "cup.and.saucer.fill", move: .idle(.cosySnuggle)),
                            SpeciesMoveInfo(title: "Stretch", subtitle: "A big cosy stretch", icon: "figure.arms.open", move: .idle(.stretch)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.cosySnuggle), .blink, .idle(.sway), .face(.sleepy), .hop]),
        SpeciesInfo(character: JellyRoster.blushID, name: "Rosie", epithet: "The rosy one",
                    signature: "Rosy blush", signatureIcon: "heart.fill",
                    lore: "Woke up in a strawberry field at sunrise, and has been a little pink in the cheeks ever since.",
                    bestAt: "Cute", bestAtKey: .cute, loves: "Donut", traits: [90, 72, 48, 30, 42],
                    moves: [SpeciesMoveInfo(title: "Rosy blush", subtitle: "Signature move", icon: "heart.fill", move: .idle(.rosyBlush)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.rosyBlush), .face(.hopeful), .blink, .hop, .blink]),
        SpeciesInfo(character: JellyRoster.sunsetID, name: "Sunset", epithet: "The glowing one",
                    signature: "Sunset glow", signatureIcon: "sun.horizon.fill",
                    lore: "Woke up at the very end of the day, as the sky poured from red to gold. Sunsets glow a little brighter when they are happy.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Donut", traits: [66, 62, 84, 44, 56],
                    moves: [SpeciesMoveInfo(title: "Sunset glow", subtitle: "Signature move", icon: "sun.horizon.fill", move: .idle(.sunsetGlow)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.sunsetGlow), .face(.excited), .blink, .idle(.sway), .hop]),
        SpeciesInfo(character: JellyRoster.cottonCandyID, name: "Sugar Cloud", epithet: "The fluffy one",
                    signature: "Candy swirl", signatureIcon: "cloud.fill",
                    lore: "Woke up spinning in a cloud of sugar at the fair. Sugar Clouds never quite stop giggling.",
                    bestAt: "Sweet", bestAtKey: .sweet, loves: "Donut", traits: [82, 86, 66, 34, 40],
                    moves: [SpeciesMoveInfo(title: "Candy swirl", subtitle: "Signature move", icon: "cloud.fill", move: .idle(.candySwirl)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.candySwirl), .face(.excited), .blink, .idle(.sway), .hop]),
        SpeciesInfo(character: JellyRoster.oceanID, name: "Ocean", epithet: "The deep one",
                    signature: "Tide sway", signatureIcon: "water.waves",
                    lore: "Woke up where the shallows turn deep, with the tide rocking it to sleep. Oceans hum along with the waves.",
                    bestAt: "Cool", bestAtKey: .cool, loves: "Sushi", traits: [56, 60, 62, 84, 46],
                    moves: [SpeciesMoveInfo(title: "Tide sway", subtitle: "Signature move", icon: "water.waves", move: .idle(.tideSway)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.tideSway), .blink, .face(.focused), .hop, .blink]),
        SpeciesInfo(character: JellyRoster.lagoonID, name: "Lagoon", epithet: "The dreamy tide",
                    signature: "Lagoon glow", signatureIcon: "drop.fill",
                    lore: "Woke up in a hidden lagoon where the light never quite settles. Lagoons are shy, but love to splash.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Ice pop", traits: [68, 60, 86, 52, 44],
                    moves: [SpeciesMoveInfo(title: "Lagoon glow", subtitle: "Signature move", icon: "drop.fill", move: .idle(.lagoonGlow)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.lagoonGlow), .face(.hopeful), .blink, .idle(.sway), .hop]),
        // spring-lineup-r1 (2026-11-21): the rest of the Lineup, sold like Opal (sold only if listed in `launchSpecials`). Never starters, classic colour only, borrowed voice.
        SpeciesInfo(character: JellyRoster.marbleID, name: "Marble", epithet: "The swirly one",
                    signature: "Ribbon swirl", signatureIcon: "scribble.variable",
                    lore: "Woke up inside a glass marble, watching the ribbons drift. Marbles still look a little dizzy and very pleased.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Ice pop", traits: [68, 66, 80, 48, 42],
                    moves: [SpeciesMoveInfo(title: "Ribbon swirl", subtitle: "Signature move", icon: "scribble.variable", move: .idle(.ribbonSwirl)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.ribbonSwirl), .face(.excited), .blink, .idle(.sway), .hop]),
        SpeciesInfo(character: JellyRoster.goldID, name: "Goldie", epithet: "The shiny one",
                    signature: "Golden gleam", signatureIcon: "sparkles",
                    lore: "Woke up at the bottom of a rainbow, still warm to the touch. Goldies love to be admired and love to share.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Donut", traits: [64, 58, 92, 46, 48],
                    moves: [SpeciesMoveInfo(title: "Golden gleam", subtitle: "Signature move", icon: "sparkles", move: .idle(.goldenGleam)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.goldenGleam), .face(.excited), .blink, .idle(.sway), .hop]),
        SpeciesInfo(character: JellyRoster.silverID, name: "Silver", epithet: "The mirror one",
                    signature: "Mirror shine", signatureIcon: "sparkle",
                    lore: "Woke up in a spoon at a tea party and saw its own funny face. Silvers wink at their reflections.",
                    bestAt: "Cool", bestAtKey: .cool, loves: "Sushi", traits: [58, 62, 82, 70, 44],
                    moves: [SpeciesMoveInfo(title: "Mirror shine", subtitle: "Signature move", icon: "sparkle", move: .idle(.mirrorShine)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.mirrorShine), .blink, .face(.focused), .hop, .blink]),
        SpeciesInfo(character: JellyRoster.rubyID, name: "Ruby", epithet: "The fiery one",
                    signature: "Ruby glow", signatureIcon: "diamond.fill",
                    lore: "Woke up in a cave where one red gem kept humming. Rubies glow a little brighter when they are loved.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Donut", traits: [76, 60, 88, 44, 52],
                    moves: [SpeciesMoveInfo(title: "Ruby glow", subtitle: "Signature move", icon: "diamond.fill", move: .idle(.rubyGlow)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.rubyGlow), .face(.excited), .blink, .idle(.sway), .hop]),
        SpeciesInfo(character: JellyRoster.midnightID, name: "Stargazer", epithet: "The quiet one",
                    signature: "Moonlit sway", signatureIcon: "moon.stars.fill",
                    lore: "Woke up under the first star of the night. Stargazers glow in the dark when they think nobody is looking.",
                    bestAt: "Cool", bestAtKey: .cool, loves: "Cookie", traits: [60, 70, 62, 82, 40],
                    moves: [SpeciesMoveInfo(title: "Moonlit sway", subtitle: "Signature move", icon: "moon.stars.fill", move: .idle(.moonlitSway)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.moonlitSway), .blink, .face(.focused), .hop, .blink]),
        SpeciesInfo(character: JellyRoster.lemonLimeID, name: "Fizzy Pop", epithet: "The zesty one",
                    signature: "Fizzy bounce", signatureIcon: "leaf.fill",
                    lore: "Woke up in a glass of lemonade with a slice of lime on the rim. Fizzy Pops never sit still for long.",
                    bestAt: "Sporty", bestAtKey: .sporty, loves: "Ice pop", traits: [58, 60, 56, 40, 86],
                    moves: [SpeciesMoveInfo(title: "Fizzy bounce", subtitle: "Signature move", icon: "leaf.fill", move: .idle(.zestyBounce)),
                            SpeciesMoveInfo(title: "Bounce", subtitle: "A happy little bounce", icon: "arrow.up", move: .idle(.bounce)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.zestyBounce), .face(.excited), .blink, .idle(.sway), .hop]),
        SpeciesInfo(character: JellyRoster.emeraldID, name: "Clover", epithet: "The leafy one",
                    signature: "Clover glow", signatureIcon: "diamond.fill",
                    lore: "Woke up in a mossy cave where a green gem hummed in the dark. Clovers are kind to everyone they meet.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Onigiri", traits: [66, 76, 80, 52, 44],
                    moves: [SpeciesMoveInfo(title: "Clover glow", subtitle: "Signature move", icon: "diamond.fill", move: .idle(.cloverLuck)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.cloverLuck), .face(.hopeful), .blink, .hop, .blink]),
        SpeciesInfo(character: JellyRoster.sapphireID, name: "Sapphire", epithet: "The royal one",
                    signature: "Sapphire glow", signatureIcon: "diamond.fill",
                    lore: "Woke up beside a deep blue pool that hummed a lullaby. Sapphires are very good at keeping secrets.",
                    bestAt: "Cool", bestAtKey: .cool, loves: "Sushi", traits: [62, 66, 76, 80, 44],
                    moves: [SpeciesMoveInfo(title: "Sapphire glow", subtitle: "Signature move", icon: "diamond.fill", move: .idle(.sapphireGlow)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.sapphireGlow), .blink, .face(.focused), .hop, .blink]),
        SpeciesInfo(character: JellyRoster.amethystID, name: "Daydream", epithet: "The dreamy one",
                    signature: "Daydream glow", signatureIcon: "diamond.fill",
                    lore: "Woke up in a lilac crystal and has been dreaming out loud ever since. Daydreams hum when they are thinking.",
                    bestAt: "Sparkly", bestAtKey: .sparkle, loves: "Cookie", traits: [70, 64, 88, 50, 42],
                    moves: [SpeciesMoveInfo(title: "Daydream glow", subtitle: "Signature move", icon: "diamond.fill", move: .idle(.daydreamFloat)),
                            SpeciesMoveInfo(title: "Twirl", subtitle: "A dreamy spin", icon: "arrow.triangle.2.circlepath", move: .idle(.tail)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.daydreamFloat), .face(.hopeful), .blink, .hop, .blink]),
        SpeciesInfo(character: JellyRoster.bronzeID, name: "Penny", epithet: "The warm one",
                    signature: "Penny shine", signatureIcon: "medal.fill",
                    lore: "Woke up beside a bell that rang once at sunrise. Pennies are proud of every little thing they win.",
                    bestAt: "Sporty", bestAtKey: .sporty, loves: "Donut", traits: [66, 60, 62, 46, 82],
                    moves: [SpeciesMoveInfo(title: "Penny shine", subtitle: "Signature move", icon: "medal.fill", move: .idle(.pennyShine)),
                            SpeciesMoveInfo(title: "Sway", subtitle: "A cosy little sway", icon: "heart.fill", move: .idle(.sway)),
                            SpeciesMoveInfo(title: "Happy hop", subtitle: "When you come home", icon: "arrow.up", move: .hop)],
                    emotes: [.idle(.pennyShine), .face(.hopeful), .blink, .hop, .blink]),
    ]

    /// The mockup's palette for the picker screen (saturated page colours sampled from the design boards; purple follows the same family).
    var look: SpeciesLook { SpeciesLook.of(character) }
}

/// Colours of one species page, taken from the design boards.
struct SpeciesLook {
    let top: Color, bottom: Color          // page gradient
    let dot: Color                         // the colour dot
    let tabFill: Color, tabLine: Color     // selected tab (light tint + outline)
    let card: Color                        // info card
    let rowHi: Color                       // the signature move row
    let padTop: Color                      // pedestal top (a white tinted a little)
    let glow: Color                        // inner glow / contact shadow on the pedestal
    var isDark = false                     // a dark page (Panda): text drawn straight on the background switches to cream
    var rimOverride: (top: Color, bottom: Color)? = nil   // pedestal side, when it should not be the page colour deepened
    /// Ink for text and icons drawn straight on the page background (cards and pills with their own light fill keep SK.ink).
    var onPage: Color { isDark ? SK.cream : SK.ink }

    static func of(_ c: Int) -> SpeciesLook {
        switch c {
        case 1: return SpeciesLook(top: Color(hex: 0xFFDD7E), bottom: Color(hex: 0xFFC04B), dot: Color(hex: 0xFFCB45), tabFill: Color(hex: 0xFFEBA9), tabLine: Color(hex: 0xF1C24C),
                                   card: Color(hex: 0xFFF8EC), rowHi: Color(hex: 0xFFEBB0), padTop: Color(hex: 0xF6EFE0), glow: Color(hex: 0xE59A52))
        case 2: return SpeciesLook(top: Color(hex: 0xACE0BF), bottom: Color(hex: 0x79C598), dot: Color(hex: 0x7FCB9E), tabFill: Color(hex: 0xD3F1DF), tabLine: Color(hex: 0x8BD1A7),
                                   card: Color(hex: 0xF9F8ED), rowHi: Color(hex: 0xD3F1DF), padTop: Color(hex: 0xE8F0EB), glow: Color(hex: 0x4F9A76))
        case 3: return SpeciesLook(top: Color(hex: 0xD1BBF3), bottom: Color(hex: 0xA98BDD), dot: Color(hex: 0xAF8FE3), tabFill: Color(hex: 0xE7DBFA), tabLine: Color(hex: 0xBA9FEA),
                                   card: Color(hex: 0xF9F6F2), rowHi: Color(hex: 0xE7DBFA), padTop: Color(hex: 0xF0ECF6), glow: Color(hex: 0x7E62B8))
        case JellyRoster.teddyID: return SpeciesLook(top: Color(hex: 0xEBC9A0), bottom: Color(hex: 0xD2A272), dot: Color(hex: 0xC99563), tabFill: Color(hex: 0xF6E3CB), tabLine: Color(hex: 0xD9AE82),
                                   card: Color(hex: 0xFBF5EC), rowHi: Color(hex: 0xF6E3CB), padTop: Color(hex: 0xF2E8DC), glow: Color(hex: 0x9A6E44))
        case JellyRoster.pearlID: return SpeciesLook(top: Color(hex: 0xE4E8F5), bottom: Color(hex: 0xB9C3E0), dot: Color(hex: 0xC4CCE6), tabFill: Color(hex: 0xEEF1FA), tabLine: Color(hex: 0xC4CCE6),
                                   card: Color(hex: 0xFAF8F5), rowHi: Color(hex: 0xEEF1FA), padTop: Color(hex: 0xF1F2F7), glow: Color(hex: 0x7C88B4))
        case JellyRoster.pandaID: return SpeciesLook(top: Color(hex: 0x3A3A40), bottom: Color(hex: 0x24242A), dot: Color(hex: 0x4A4A4F), tabFill: Color(hex: 0xE6E6E8), tabLine: Color(hex: 0xB4B4BA),
                                   card: Color(hex: 0xF9F8F0), rowHi: Color(hex: 0xE6E6E8), padTop: Color(hex: 0xF2F2F2), glow: Color(hex: 0x6A6A70),
                                   isDark: true, rimOverride: (Color(hex: 0x8A8A90), Color(hex: 0x65656B)))
        case JellyRoster.opalID: return SpeciesLook(top: Color(hex: 0xF6D9EE), bottom: Color(hex: 0xCBD8F6), dot: Color(hex: 0xE6C8F0), tabFill: Color(hex: 0xF3E8FA), tabLine: Color(hex: 0xD9C4F0),
                                   card: Color(hex: 0xFBF8F6), rowHi: Color(hex: 0xF3E8FA), padTop: Color(hex: 0xF4F1F8), glow: Color(hex: 0x9A8CC4))
        case JellyRoster.mooID: return SpeciesLook(top: Color(hex: 0xE4EBEE), bottom: Color(hex: 0xB3BFC8), dot: Color(hex: 0x9AA6AE), tabFill: Color(hex: 0xEEF2F4), tabLine: Color(hex: 0xB3BFC8),
                                   card: Color(hex: 0xFAF8F5), rowHi: Color(hex: 0xEEF2F4), padTop: Color(hex: 0xF1F3F4), glow: Color(hex: 0x6F7C86))
        case JellyRoster.cocoaID: return SpeciesLook(top: Color(hex: 0xEAD2B8), bottom: Color(hex: 0xC29A74), dot: Color(hex: 0xB88A62), tabFill: Color(hex: 0xF6E7D6), tabLine: Color(hex: 0xD2AE88),
                                   card: Color(hex: 0xFBF5EE), rowHi: Color(hex: 0xF6E7D6), padTop: Color(hex: 0xF3EADF), glow: Color(hex: 0x8A6244))
        case JellyRoster.blushID: return SpeciesLook(top: Color(hex: 0xFBD8E0), bottom: Color(hex: 0xEBA8BB), dot: Color(hex: 0xEE9FB4), tabFill: Color(hex: 0xFCE6EC), tabLine: Color(hex: 0xEDB5C5),
                                   card: Color(hex: 0xFCF6F4), rowHi: Color(hex: 0xFCE6EC), padTop: Color(hex: 0xF7EDEF), glow: Color(hex: 0xB86A82))
        case JellyRoster.sunsetID: return SpeciesLook(top: Color(hex: 0xFFC98F), bottom: Color(hex: 0xF2767A), dot: Color(hex: 0xF58A55), tabFill: Color(hex: 0xFFE2C4), tabLine: Color(hex: 0xF5A78A),
                                   card: Color(hex: 0xFFF6EC), rowHi: Color(hex: 0xFFE2C4), padTop: Color(hex: 0xF8EDE3), glow: Color(hex: 0xC4534F))
        case JellyRoster.cottonCandyID: return SpeciesLook(top: Color(hex: 0xF9CBE2), bottom: Color(hex: 0xB8C9F4), dot: Color(hex: 0xCDA8F0), tabFill: Color(hex: 0xF4E6FA), tabLine: Color(hex: 0xD3BDF0),
                                   card: Color(hex: 0xFBF7F8), rowHi: Color(hex: 0xF4E6FA), padTop: Color(hex: 0xF5EFF6), glow: Color(hex: 0x9C84C8))
        case JellyRoster.oceanID: return SpeciesLook(top: Color(hex: 0x95D8E8), bottom: Color(hex: 0x3F7CC6), dot: Color(hex: 0x4FA9E8), tabFill: Color(hex: 0xD2ECF8), tabLine: Color(hex: 0x82BEE6),
                                   card: Color(hex: 0xF6F8F8), rowHi: Color(hex: 0xD2ECF8), padTop: Color(hex: 0xE9F1F5), glow: Color(hex: 0x2E5A96))
        case JellyRoster.lagoonID: return SpeciesLook(top: Color(hex: 0xB8A6F0), bottom: Color(hex: 0x5CCFD0), dot: Color(hex: 0xA070E8), tabFill: Color(hex: 0xE3DAFA), tabLine: Color(hex: 0xB9A3EA),
                                   card: Color(hex: 0xF8F6F8), rowHi: Color(hex: 0xE3DAFA), padTop: Color(hex: 0xEFEDF6), glow: Color(hex: 0x5D4AA8))
        case JellyRoster.marbleID: return SpeciesLook(top: Color(hex: 0xC6F0EA), bottom: Color(hex: 0x7FD3CB), dot: Color(hex: 0x6CCBC2), tabFill: Color(hex: 0xDDF6F2), tabLine: Color(hex: 0x9FDCD5),
                                   card: Color(hex: 0xF8FBFA), rowHi: Color(hex: 0xDDF6F2), padTop: Color(hex: 0xEAF4F3), glow: Color(hex: 0x3E9A92))
        case JellyRoster.goldID: return SpeciesLook(top: Color(hex: 0xF8E3A0), bottom: Color(hex: 0xE8BE45), dot: Color(hex: 0xE0B03A), tabFill: Color(hex: 0xFBEFC8), tabLine: Color(hex: 0xE8C970),
                                   card: Color(hex: 0xFCF8EC), rowHi: Color(hex: 0xFBEFC8), padTop: Color(hex: 0xF4EEDD), glow: Color(hex: 0xA8821E))
        case JellyRoster.silverID: return SpeciesLook(top: Color(hex: 0xE3E6EE), bottom: Color(hex: 0xB4BAC8), dot: Color(hex: 0xA9B0C0), tabFill: Color(hex: 0xEEF0F5), tabLine: Color(hex: 0xC3C9D6),
                                   card: Color(hex: 0xF8F9FB), rowHi: Color(hex: 0xEEF0F5), padTop: Color(hex: 0xF0F1F5), glow: Color(hex: 0x6F7A92))
        case JellyRoster.rubyID: return SpeciesLook(top: Color(hex: 0xF2A3B8), bottom: Color(hex: 0xD04A72), dot: Color(hex: 0xC43B64), tabFill: Color(hex: 0xFBD9E3), tabLine: Color(hex: 0xE08BA5),
                                   card: Color(hex: 0xFCF5F6), rowHi: Color(hex: 0xFBD9E3), padTop: Color(hex: 0xF5ECEF), glow: Color(hex: 0x9A2A4E))
        case JellyRoster.midnightID: return SpeciesLook(top: Color(hex: 0x3A3850), bottom: Color(hex: 0x1F1E30), dot: Color(hex: 0x4A4862), tabFill: Color(hex: 0xE4E2EE), tabLine: Color(hex: 0xB0AEC4),
                                   card: Color(hex: 0xF8F7FA), rowHi: Color(hex: 0xE4E2EE), padTop: Color(hex: 0xF1F0F5), glow: Color(hex: 0x6D6A94),
                                   isDark: true, rimOverride: (Color(hex: 0x8A8A98), Color(hex: 0x6A6A78)))
        case JellyRoster.lemonLimeID: return SpeciesLook(top: Color(hex: 0xFBF08A), bottom: Color(hex: 0xB5E04F), dot: Color(hex: 0xD6E64A), tabFill: Color(hex: 0xFDF8C6), tabLine: Color(hex: 0xD3E78A),
                                   card: Color(hex: 0xFCFCEE), rowHi: Color(hex: 0xF4F8CC), padTop: Color(hex: 0xF3F5E4), glow: Color(hex: 0x7A9A22))
        case JellyRoster.emeraldID: return SpeciesLook(top: Color(hex: 0x8FE0B8), bottom: Color(hex: 0x2FAE7A), dot: Color(hex: 0x27A06C), tabFill: Color(hex: 0xD0F2E2), tabLine: Color(hex: 0x7FCFAA),
                                   card: Color(hex: 0xF6FBF8), rowHi: Color(hex: 0xD0F2E2), padTop: Color(hex: 0xE8F2EC), glow: Color(hex: 0x1F7A52))
        case JellyRoster.sapphireID: return SpeciesLook(top: Color(hex: 0x9DB6F2), bottom: Color(hex: 0x3F5FC8), dot: Color(hex: 0x3753B8), tabFill: Color(hex: 0xD6E0FA), tabLine: Color(hex: 0x8FA8E6),
                                   card: Color(hex: 0xF6F8FC), rowHi: Color(hex: 0xD6E0FA), padTop: Color(hex: 0xE9EEF8), glow: Color(hex: 0x28408F))
        case JellyRoster.amethystID: return SpeciesLook(top: Color(hex: 0xD9B4F4), bottom: Color(hex: 0x9B52D6), dot: Color(hex: 0x8F46CC), tabFill: Color(hex: 0xEBD9FA), tabLine: Color(hex: 0xC49BE8),
                                   card: Color(hex: 0xFAF6FC), rowHi: Color(hex: 0xEBD9FA), padTop: Color(hex: 0xF2ECF7), glow: Color(hex: 0x6A2FA0))
        case JellyRoster.bronzeID: return SpeciesLook(top: Color(hex: 0xF0C79A), bottom: Color(hex: 0xC27A3A), dot: Color(hex: 0xB86F2F), tabFill: Color(hex: 0xF8E2CB), tabLine: Color(hex: 0xDDAE80),
                                   card: Color(hex: 0xFCF6EF), rowHi: Color(hex: 0xF8E2CB), padTop: Color(hex: 0xF4EBE2), glow: Color(hex: 0x8A4F1E))
        default: return SpeciesLook(top: Color(hex: 0x9DD0F2), bottom: Color(hex: 0x6DADE0), dot: Color(hex: 0x79B7E6), tabFill: Color(hex: 0xD4EAFA), tabLine: Color(hex: 0x8DC1EA),
                                    card: Color(hex: 0xF8F6F1), rowHi: Color(hex: 0xD4EAFA), padTop: Color(hex: 0xEAF0F5), glow: Color(hex: 0x4F83B5))
        }
    }
    /// Pedestal side: lighter under the top edge, darker at the bottom (the page colour, deepened).
    var rimTop: Color { rimOverride?.top ?? Self.shade(bottom, 0.98) }
    var rimBottom: Color { rimOverride?.bottom ?? Self.shade(bottom, 0.76) }
    static func shade(_ c: Color, _ k: Double) -> Color {
        let u = UIColor(c); var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.getRed(&r, green: &g, blue: &b, alpha: &a)
        return Color(red: Double(r) * k, green: Double(g) * k, blue: Double(b) * k)
    }
}
