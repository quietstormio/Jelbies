//
//  NameIdeas.swift
//  The naming step's "Ideas:" chips: a curated, kid-safe list of cute names per species (about 12 each, matching the species' vibe). The three chips for a candidate are
//  deterministic (species + candidate index), never a name already used at home (case-insensitive), and the first one is always `JellyRoster.suggestedName`.
//

import Foundation

nonisolated enum NameIdeas {
    /// By species id: EVERY species 0..<JellyRoster.knownCount has a hand-written list here (entry 0 is its base name; NameIdeasTests fails for a species left out, and for a list under 10 names).
    /// Every name is `JellyRoster.nameLimit` letters or fewer (the name field's limit).
    static let pool: [Int: [String]] = [
        0: ["Bob", "Bloop", "Drizzle", "Pebble", "Misty", "Dewdrop", "Skye", "Bubbles", "Marlin", "Indigo", "Puddle", "Waves"],
        1: ["Pip", "Sunny", "Butter", "Nugget", "Honey", "Daisy", "Sunbeam", "Biscuit", "Goldie", "Zest", "Muffin", "Peaches"],
        2: ["Moss", "Fern", "Clover", "Sprout", "Pickle", "Basil", "Olive", "Mochi", "Sage", "Willow", "Minty", "Pea"],
        3: ["Lavender", "Lilac", "Twinkle", "Dreamy", "Orchid", "Violet", "Wisp", "Luna", "Starlight", "Plum", "Fluff", "Breeze"],
        4: ["Teddy", "Cocoa", "Biscuit", "Honey", "Cookie", "Peanut", "Mocha", "Toffee", "Maple", "Cinnamon", "Waffle", "Cuddles"],
        5: ["Pearl", "Shimmer", "Opal", "Glimmer", "Sparkle", "Moonbeam", "Shelly", "Marble", "Coral", "Glow", "Tinsel", "Bubbly"],
        6: ["Panda", "Bamboo", "Domino", "Inkblot", "Patches", "Pogo", "Bao", "Button", "Inky", "Tofu", "Dotty", "Zigzag"],
        13: ["Moomoo", "Moo", "Daisy", "Patches", "Buttercup", "Clover", "Bessie", "Dot", "Spot", "Milkshake", "Molly", "Domino"],
        14: ["Cocoa", "Mocha", "Fudge", "Brownie", "Toffee", "Truffle", "Hazel", "Latte", "Cacao", "Biscotti", "Nutmeg", "Cinnamon"],
        15: ["Rosie", "Blush", "Petal", "Peony", "Berry", "Strawberry", "Posy", "Rosebud", "Taffy", "Cherry", "Pinky"],
        16: ["Sunset", "Ember", "Blaze", "Amber", "Dusk", "Marigold", "Flare", "Saffron", "Tangerine", "Glow", "Embers", "Apricot"],
        19: ["Sugar Cloud", "Floss", "Sugar", "Candy", "Puff", "Pixie", "Sprinkle", "Taffy", "Spun", "Fluffy", "Bonbon", "Meringue"],
        20: ["Ocean", "Tide", "Wave", "Marina", "Coral", "Splash", "Reef", "Brine", "Neptune", "Kelp", "Drift", "Pearly"],
        22: ["Lagoon", "Mermaid", "Lily", "Shimmer", "Ripple", "Cove", "Tropic", "Atoll", "Siren", "Surf", "Misty", "Opaline"],
        9: ["Marble", "Swirl", "Ribbon", "Milky", "Ripple", "Mist", "Pebble", "Glassy", "Twirl", "Wisp", "Cloud", "Aqua"],
        10: ["Goldie", "Gold", "Nugget", "Midas", "Gleam", "Treasure", "Honey", "Sunny", "Aurum", "Glint", "Ducat", "Shine"],
        11: ["Silver", "Chrome", "Mirror", "Spoon", "Quick", "Frost", "Tinsel", "Sterling", "Ripple", "Moon", "Glint", "Nickel"],
        17: ["Ruby", "Cherry", "Garnet", "Rosie", "Ember", "Scarlet", "Poppy", "Crimson", "Jewel", "Berry", "Blaze", "Rouge"],
        18: ["Stargazer", "Midnight", "Luna", "Raven", "Onyx", "Shadow", "Twilight", "Orion", "Nox", "Cosmo", "Inky", "Dusk"],
        21: ["Fizzy Pop", "Zest", "Citrus", "Fizz", "Limey", "Soda", "Zing", "Pomelo", "Tangy", "Kiwi", "Lemony", "Spritz"],
        23: ["Clover", "Fern", "Jade", "Emerald", "Ivy", "Moss", "Willow", "Basil", "Verde", "Sage", "Olive", "Glade"],
        24: ["Sapphire", "Azure", "Indigo", "Cobalt", "Navy", "Royal", "Sky", "Marine", "Denim", "Blue", "Cosmo", "Lapis"],
        25: ["Daydream", "Violet", "Lilac", "Orchid", "Plum", "Iris", "Mystic", "Lavender", "Grape", "Wisteria", "Dream", "Crystal"],
        26: ["Penny", "Copper", "Bronze", "Rusty", "Amber", "Chestnut", "Bell", "Medal", "Ginger", "Autumn", "Brass", "Toffee"],
        27: ["Rose Gold", "Rosa", "Blossom", "Coral", "Petal", "Peach", "Dawn", "Ember", "Honey", "Glow", "Shimmer", "Rosette"],
        28: ["Titanium", "Titan", "Steel", "Slate", "Anvil", "Atlas", "Storm", "Granite", "Flint", "Cobalt", "Iron", "Bolt"],
        7: ["Tiger", "Stripes", "Tango", "Ginger", "Marmalade", "Pumpkin", "Rory", "Mango", "Paprika", "Whiskers", "Cheddar", "Rumble"],
        8: ["Berry", "Strawberry", "Jam", "Sundae", "Blossom", "Sweetie", "Bloom", "Smoothie", "Parfait", "Lollipop", "Fraise", "Jubilee"],
        12: ["Opal", "Prism", "Rainbow", "Iris", "Fizz", "Pastel", "Bubbles", "Candy", "Sorbet", "Gleam", "Swirl", "Confetti"],
    ]

    /// Three ideas for candidate `index` (0...2) of `species`: the suggested name first, then two from the species' list (a different pair for each candidate).
    static func ideas(species: Int, index: Int, taken: [String]) -> [String] {
        let sp = min(max(species, 0), JellyRoster.knownCount - 1)
        let used = Set(taken.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        var out = [JellyRoster.suggestedName(species: sp, taken: taken)]
        let list = pool[sp] ?? []
        let n = list.count
        guard n > 0 else { return out }
        let start = 1 + min(max(index, 0), 2) * 3          // 1, 4, 7 (entry 0 is the base name, already first)
        var k = 0
        while out.count < 3, k < n * 2 {
            let name = list[(start + k) % n]
            k += 1
            if used.contains(name.lowercased()) || out.contains(where: { $0.lowercased() == name.lowercased() }) { continue }
            out.append(name)
        }
        return out
    }
}
