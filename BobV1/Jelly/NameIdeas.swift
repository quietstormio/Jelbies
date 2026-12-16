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
        0: ["Bob", "Bloop", "Drizzle", "Pebble", "Misty", "Dewdrop", "Skye", "Bubbles", "Marlin", "Indigo", "Puddle", "Waves", "Bluebell", "Raindrop", "Splashy", "Dippy", "Cloudy", "Bluey", "Wobbles", "Jellybean"],
        1: ["Pip", "Sunny", "Butter", "Nugget", "Honey", "Daisy", "Sunbeam", "Biscuit", "Goldie", "Zest", "Muffin", "Peaches", "Sunshine", "Custard", "Ducky", "Banana", "Lemon Drop", "Chickie", "Mellow", "Cheery"],
        2: ["Moss", "Fern", "Clover", "Sprout", "Pickle", "Basil", "Olive", "Mochi", "Sage", "Willow", "Minty", "Pea", "Leafy", "Froggy", "Lilypad", "Hopper", "Bugsy", "Dewy", "Tadpole", "Squish"],
        3: ["Lavender", "Lilac", "Twinkle", "Dreamy", "Orchid", "Violet", "Wisp", "Luna", "Starlight", "Plum", "Fluff", "Breeze", "Fairy", "Flutter", "Wishes", "Lullaby", "Dove", "Petunia", "Twirly", "Angel"],
        4: ["Teddy", "Cocoa", "Biscuit", "Honey", "Cookie", "Peanut", "Mocha", "Toffee", "Maple", "Cinnamon", "Waffle", "Cuddles", "Gummy", "Snuggles", "Cubby", "Fuzzy", "Honeybun", "Pudding", "Bearie", "Cuddlebug"],
        5: ["Pearl", "Shimmer", "Opal", "Glimmer", "Sparkle", "Moonbeam", "Shelly", "Marble", "Coral", "Glow", "Tinsel", "Bubbly", "Snowy", "Feather", "Frosty", "Snowdrop", "Halo", "Dovey", "Lacey", "Swan"],
        6: ["Panda", "Bamboo", "Domino", "Inkblot", "Patches", "Pogo", "Bao", "Button", "Inky", "Tofu", "Dotty", "Zigzag", "Chubby", "Oreo", "Dumpling", "Pandy", "Cubbie", "Snowball", "Pawpaw", "Beanie"],
        13: ["Moomoo", "Moo", "Daisy", "Patches", "Buttercup", "Clover", "Bessie", "Dot", "Spot", "Milkshake", "Molly", "Domino", "Cowbell", "Clarabelle", "Buttermilk", "Milkdrop", "Meadow", "Mabel", "Cuddlemoo", "Annabelle"],
        14: ["Cocoa", "Mocha", "Fudge", "Brownie", "Toffee", "Truffle", "Hazel", "Latte", "Cacao", "Biscotti", "Nutmeg", "Cinnamon", "Choco", "Chippy", "Cupcake", "Mudpie", "Nibbles", "Gooey", "Marshmallow", "Yummy"],
        15: ["Rosie", "Blush", "Petal", "Peony", "Berry", "Strawberry", "Posy", "Rosebud", "Taffy", "Cherry", "Pinky", "Bubblegum", "Cupid", "Sweetheart", "Lovebug", "Valentine", "Honeybee", "Flamingo", "Darling"],
        16: ["Sunset", "Ember", "Blaze", "Amber", "Dusk", "Marigold", "Flare", "Saffron", "Tangerine", "Glow", "Embers", "Apricot", "Clementine", "Sunrise", "Sparky", "Toasty", "Campfire", "Flicker", "Papaya", "Sundown"],
        19: ["Sugar Cloud", "Floss", "Sugar", "Candy", "Puff", "Pixie", "Sprinkle", "Taffy", "Spun", "Fluffy", "Bonbon", "Meringue", "Candyfloss", "Gumdrop", "Lolly", "Puffball", "Sherbet", "Cottonball", "Dollop", "Whimsy"],
        20: ["Ocean", "Tide", "Wave", "Marina", "Coral", "Splash", "Reef", "Brine", "Neptune", "Kelp", "Drift", "Pearly", "Seaside", "Sandy", "Sailor", "Anchor", "Harbor", "Seabreeze", "Shoreline", "Voyage"],
        22: ["Lagoon", "Mermaid", "Lily", "Shimmer", "Ripple", "Cove", "Tropic", "Atoll", "Siren", "Surf", "Misty", "Opaline", "Mermie", "Seashell", "Nixie", "Paradise", "Coconut", "Palmy", "Sparkletail", "Isla"],
        9: ["Marble", "Swirl", "Ribbon", "Milky", "Ripple", "Mist", "Pebble", "Glassy", "Twirl", "Wisp", "Cloud", "Aqua", "Swirly", "Glossy", "Orbie", "Snowglobe", "Glassie", "Frosted", "Sparkly", "Dazzle"],
        10: ["Goldie", "Gold", "Nugget", "Midas", "Gleam", "Treasure", "Honey", "Sunny", "Aurum", "Glint", "Ducat", "Shine", "Glitter", "Golden", "Goldilocks", "Trophy", "Honeycomb", "Bling", "Crown", "Lucky"],
        11: ["Silver", "Chrome", "Mirror", "Spoon", "Quick", "Frost", "Tinsel", "Sterling", "Ripple", "Moon", "Glint", "Nickel", "Zoom", "Comet", "Zippy", "Sleek", "Speedy", "Snowflake", "Gadget", "Robo"],
        17: ["Ruby", "Cherry", "Garnet", "Rosie", "Ember", "Scarlet", "Poppy", "Crimson", "Jewel", "Berry", "Blaze", "Rouge", "Ladybug", "Apple", "Cardinal", "Robin", "Rudy", "Firecracker", "Hearty", "Lovey"],
        18: ["Stargazer", "Midnight", "Luna", "Raven", "Onyx", "Shadow", "Twilight", "Orion", "Nox", "Cosmo", "Inky", "Dusk", "Galaxy", "Nebula", "Stardust", "Moonie", "Owlet", "Sleepy", "Starry", "Cosmic"],
        21: ["Fizzy Pop", "Zest", "Citrus", "Fizz", "Limey", "Soda", "Zing", "Pomelo", "Tangy", "Kiwi", "Lemony", "Spritz", "Lemonade", "Limeade", "Popsicle", "Slushie", "Sparkler", "Tickle", "Bouncy", "Jumpy"],
        23: ["Clover", "Fern", "Jade", "Emerald", "Ivy", "Moss", "Willow", "Basil", "Verde", "Sage", "Olive", "Glade", "Shamrock", "Forest", "Evergreen", "Pinecone", "Leaflet", "Woodsy", "Treetop", "Acorn"],
        24: ["Sapphire", "Azure", "Indigo", "Cobalt", "Navy", "Royal", "Sky", "Marine", "Denim", "Blue", "Cosmo", "Lapis", "Bluejay", "Skylark", "Blueberry", "Periwinkle", "Cornflower", "Bluebird", "Sparrow", "Skyler"],
        25: ["Daydream", "Violet", "Lilac", "Orchid", "Plum", "Iris", "Mystic", "Lavender", "Grape", "Wisteria", "Dream", "Crystal", "Unicorn", "Magic", "Wizard", "Mauve", "Fantasy", "Wonder", "Charm", "Fairytale"],
        26: ["Penny", "Copper", "Bronze", "Rusty", "Amber", "Chestnut", "Bell", "Medal", "Ginger", "Autumn", "Brass", "Toffee", "Foxy", "Squirrel", "Nutty", "Hazelnut", "Kettle", "Teapot", "Conker", "Cricket"],
        27: ["Rose Gold", "Rosa", "Blossom", "Coral", "Petal", "Peach", "Dawn", "Ember", "Honey", "Glow", "Shimmer", "Rosette", "Princess", "Tiara", "Ballerina", "Dainty", "Lovely", "Sugarplum", "Glamour", "Cutie"],
        28: ["Titanium", "Titan", "Steel", "Slate", "Anvil", "Atlas", "Storm", "Granite", "Flint", "Cobalt", "Iron", "Bolt", "Rocket", "Knight", "Mighty", "Sturdy", "Hero", "Turbo", "Gizmo", "Tank"],
        7: ["Tiger", "Stripes", "Tango", "Ginger", "Marmalade", "Pumpkin", "Rory", "Mango", "Paprika", "Whiskers", "Cheddar", "Rumble", "Stripey", "Roary", "Pounce", "Jungle", "Safari", "Tabby", "Kitty", "Purrsy"],
        8: ["Berry", "Strawberry", "Jam", "Sundae", "Blossom", "Sweetie", "Bloom", "Smoothie", "Parfait", "Lollipop", "Fraise", "Jubilee", "Raspberry", "Cranberry", "Jelly", "Fruity", "Berrybun", "Tartlet", "Cobbler", "Juicy"],
        12: ["Opal", "Prism", "Rainbow", "Iris", "Fizz", "Pastel", "Bubbles", "Candy", "Sorbet", "Gleam", "Swirl", "Confetti", "Colorful", "Starshine", "Carnival", "Joyful", "Sunshower", "Hopscotch", "Merry", "Glee"],
    ]

    /// Three ideas for candidate `index` (0...2) of `species`: the suggested name first, then two from the species' list (a different pair for each candidate).
    static func ideas(species: Int, index: Int, taken: [String]) -> [String] {
        let sp = min(max(species, 0), JellyRoster.knownCount - 1)
        let used = Set(taken.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        var out = [JellyRoster.suggestedName(species: sp, taken: taken)]
        let list = pool[sp] ?? []
        let n = list.count
        guard n > 0 else { return out }
        // Entry 0 is the base name (already first); the other entries are walked in a ring. The window starts 1, 4, 7 for the three candidates, shifted by a day-based step so the longer lists
        // all get shown over time (steady within a day, so the chips never flicker while the naming step is open).
        let ring = max(n - 1, 1)
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let start = (min(max(index, 0), 2) * 3 + (day * 2) % ring) % ring
        var k = 0
        while out.count < 3, k < ring * 2 {
            let name = list[1 + (start + k) % ring]
            k += 1
            if used.contains(name.lowercased()) || out.contains(where: { $0.lowercased() == name.lowercased() }) { continue }
            out.append(name)
        }
        return out
    }
}
