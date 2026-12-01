//
//  ParkWordLists.swift
//  The hand-written Park text (park-handwritten-r1): visitor names, one-line personalities and the friendship level-up lines. The Park no longer asks any model to write
//  text; everything a player reads here is in these lists. One entry per line so a reviewer can read them; ParkWordListTests checks every entry against the deny lists.
//

import Foundation

nonisolated extension ParkWords {
    /// New visitor names (foods, sweets, nature, weather, sky, sea, gems-lite, sounds). Disjoint from the stock names, the competition names and every species / look name.
    static let moreNames: [String] = [
        // foods
        "Almond", "Apricot", "Bagel", "Banana", "Beet", "Brownie", "Cannoli", "Caramel", "Celery", "Cherry", "Chestnut", "Chive", "Cinnamon",
        "Clove", "Crouton", "Cupcake", "Custard", "Eclair", "Edamame", "Fudge", "Gelato", "Gnocchi", "Granola", "Grape", "Guava", "Hazelnut", "Jam", "Kumquat",
        "Lychee", "Macaron", "Mandarin", "Meringue", "Nectarine", "Papaya", "Parsnip", "Pear", "Pecan", "Pepper", "Pistachio", "Popcorn", "Praline", "Quinoa",
        "Radish", "Raspberry", "Ricotta", "Rhubarb", "Saffron", "Sorbet", "Strudel", "Tapioca", "Tartlet", "Tiramisu", "Toast", "Tomato", "Turnip", "Vanilla",
        "Walnut", "Wafer", "Yam", "Zucchini", "Crumble", "Fritter", "Pasta", "Pie", "Cheddar", "Brie", "Gouda", "Crepe", "Scone", "Doughnut", "Bao", "Miso",
        "Nori", "Yuzu", "Sushi", "Bento", "Onigiri", "Udon", "Ramen", "Hummus", "Falafel", "Pita", "Thyme", "Sage", "Parsley", "Dill", "Cumin", "Paprika",
        "Blueberry", "Cranberry", "Currant", "Fig Roll", "Lentil", "Barley", "Oat", "Rye", "Millet", "Sesame Bun", "Bun Bun", "Pom Pom",
        // sweets
        "Candy", "Donut", "Fondant", "Gummy", "Jelly Bean", "Jammy", "Licorice", "Marzipan", "Nougat", "Peppermint",
        "Sugar Plum", "Sprinkle", "Toffee Bun", "Treacle", "Waffle", "Cotton", "Bubblegum", "Sweetie", "Syrup", "Trifle", "Cream Puff",
        "Candied", "Crispy", 
        // nature
        "Aspen", "Bramble", "Bloom", "Blossom", "Briar", "Bud", "Cattail", "Daisy", "Dandelion", "Foxglove", "Heather", "Holly", "Iris", "Jasmine",
        "Lilac", "Lily", "Marigold", "Meadow", "Oak", "Pine", "Petal", "Pinecone", "Primrose", "Rosemary", "Sorrel", "Sprig", "Sunflower", "Thistle", "Tulip",
        "Twig", "Wisteria", "Birch", "Cedar", "Elm", "Hickory", "Linden", "Laurel", "Magnolia", "Orchid", "Peony", "Reed", "Rowan", "Sequoia", "Tansy", "Wren",
        "Robin", "Finch", "Sparrow", "Bunny", "Firefly", "Ladybug", "Dragonfly", "Pollen", "Brook", "Creek", "Dell", "Glen", "Grove", "Hollow", "Bluebell",
        "Chipmunk", "Hedgie", "Kit", "Squirrel", "Toad", "Fawn", "Lamb", "Duckling", "Cub", "Owlet", "Gosling", "Chick", 
        "Leafy", "Fernie", "Thicket", 
        // weather
        "Drizzle", "Mist", "Breeze", "Gust", "Rainbow", "Sunbeam", "Fluff", "Flurry", "Snowball", "Snowdrop", "Frost", "Dewy", "Misty", "Windy", "Drip",
        "Shower", "Haze", "Glow", "Twilight", "Sunrise", "Dawn", "Dusk", "Sunshine", "Raindrop", "Snowflake", "Cloudlet", "Puff", "Warmth",
        // sky
        "Cumulus", "Cirrus", "Comet", "Galaxy", "Meteor", "Nebula", "Orbit", "Star", "Starlet", "Stardust", "Lunar", "Luna", "Moonbeam", "Moonlight", "Nova",
        "Sol", "Skylark", "Kite", "Balloon", "Astro", "Cosmic", "Eclipse", "Solstice", "Orion", "Celeste", "Vega", 
        // sea
        "Anchor", "Barnacle", "Clam", "Cove", "Dolphin", "Driftwood", "Gull", "Harbor", "Kelp", "Krill", "Limpet", "Minnow", "Narwhal", "Periwinkle",
        "Porpoise", "Reef", "Shelly", "Shoal", "Snorkel", "Starfish", "Sunfish", "Tadpole", "Tide", "Tidepool", "Urchin", "Wave", "Waverly", "Whale",
        "Otter", "Puffin", "Pelican", "Seal", "Walrus", "Squid", "Shrimp", "Oyster", "Conch", "Cowrie", "Sandbar", "Splash", "Sprat", "Seashell",
        "Bubblet", "Ripple",
        // gems-lite
        "Beryl", "Citrine", "Garnet", "Topaz", "Quartz", "Onyx", "Agate", "Jasper", "Moonstone", "Sunstone", "Peridot", "Tourmaline", "Zircon", "Spinel",
        "Jet", "Lapis", "Aqua", "Gemma", "Crystal", "Glitter", "Sparkle", "Shimmer", "Glint", "Prism", "Diamond", "Turquoise", "Obsidian", 
        // sounds
        "Blip", "Boing", "Chime", "Chirp", "Chirpy", "Clink", "Clop", "Ding", "Dingle", "Hum", "Hummy", "Jingle", "Kerplop", "Plink", "Plop", "Pitter", "Patter",
        "Pop", "Purr", "Rustle", "Swish", "Tink", "Tippy", "Trill", "Twang", "Whistle", "Whoosh", "Wobble", "Zing", "Zoom", "Zap", "Zonk", "Thrum", 
        "Squeaky", "Fizzle", "Crackle", "Crinkle", "Dingdong", "Tingle", "Whirr", "Whirl", "Glimmer", "Jangle", "Hush", "Lullaby", "Melody", "Harmony",
        "Tempo", "Waltz", "Banjo", "Uke", "Kazoo", "Bongo", "Maraca",
        // cute extras
        "Dinky", "Dotty", "Fidget", "Flicker", "Frolic", "Gleam", "Jumble", "Kettle", "Lolly", "Mopsy", "Nubby", "Pipsqueak", "Puddle Pup",
        "Snuggle", "Sunny Bun", "Tumbles", "Twiggy", "Wibble", "Wonky", "Zest", "Bobbin", "Cuddlebug", "Fluffin", "Gumboot", "Humbug", 
        "Pompom", "Tiptoe", 
    ]

    /// One-line personalities. The first three of each style are the original hand-written ones (still recognised in old saves; see `legacyBlurbs`).
    static let energeticBlurbs: [String] = [
        "Never stops bouncing.", "Races everyone to the slide.", "Always the first to zoom.",
        "Hops first and asks questions later.", "Has springs where the knees should be.", "Can't sit still, not even for a snack.",
        "Zooms round the lawn for fun.", "Bounces higher every single day.", "Loves a good sprint across the grass.",
        "Wakes up already wiggling.", "Zips from flower to flower.", "Treats every path like a race track.",
        "Turns cartwheels when no one is looking.", "Full of fizz and zoomies.", "Spins in circles just because.",
        "Bounces off the nearest hill.", "Is out the door before the sun.", "Can out-hop anybody in the park.",
        "Dashes about with a big grin.", "Skips instead of walking.", "Practises jumps all afternoon.",
        "Always has one more lap in them.", "Wiggles the whole way down the path.", "Runs ahead and waits at the tree.",
        "Bursts with wild bouncy energy.",
    ]
    static let calmBlurbs: [String] = [
        "Loves a quiet sit in the sun.", "Takes everything nice and slow.", "Hums softly to the flowers.",
        "Watches the clouds drift past.", "Is happiest under a shady tree.", "Moves like a gentle breeze.",
        "Naps on the warmest rock.", "Counts the ripples in the pond.", "Never rushes, never worries.",
        "Sways quietly to the wind.", "Likes a soft spot of grass.", "Savours every single sunbeam.",
        "Is quiet, kind and cozy.", "Collects peaceful little moments.", "Sits and smiles at the ladybugs.",
        "Strolls at a dreamy pace.", "Listens to the leaves rustle.", "Finds calm in a tiny puddle.",
        "Hums along with the crickets.", "Likes watching the world go by.", "Rests a while after every step.",
        "Is a soft, slow, sleepy sort.", "Loves the hush of the afternoon.", "Takes the long way round, on purpose.",
        "Breathes in the flower scents.",
    ]
    static let playfulBlurbs: [String] = [
        "Giggles at everything.", "Always up for a silly twirl.", "Dances when nobody is looking.",
        "Invents a new trick every visit.", "Makes up songs about the clouds.", "Loves a surprise and a twirl.",
        "Plays hide and seek behind the trees.", "Pulls the funniest faces.", "Tells jokes to the daisies.",
        "Wobbles on purpose to be silly.", "Wears a cheeky little grin.", "Can turn anything into fun.",
        "Tickles the grass with happy feet.", "Hides and then says boo.", "Dreams up wild new tricks.",
        "Bounces a pebble like a ball.", "Does a happy wiggle for no reason.", "Pretends the slide is a rocket.",
        "Chases bubbles round the park.", "Makes friends laugh with a funny hop.", "Hums silly tunes all day.",
        "Twirls until the world is spinning.", "Plays tag with the shadows.", "Dances with the dandelions.",
        "Has a joke for every flower.",
    ]
    static let balancedBlurbs: [String] = [
        "Friendly with everyone.", "Happy to play or to rest.", "Likes a bit of everything.",
        "Fits in wherever they go.", "Up for a stroll or a sit.", "Takes each day as it comes.",
        "Says hello to every flower.", "Enjoys fun and quiet equally.", "Is easy to be around.",
        "Has a kind word for everyone.", "Splits the day between rest and fun.", "Warm, steady and cheerful.",
        "Shares the shade and the sun.", "Joins in when invited.", "Is good company on any day.",
        "Brings a happy smile along.", "Likes the park just the way it is.", "Always has time to chat.",
        "Loves a little of everything.", "Comfy in the sun or the shade.", "Is a friend to the whole lawn.",
        "Waves hello and hops along.", "Balances bounce and calm.", "Never too busy for a hello.",
        "Likes to wander and see who is about.",
    ]
    /// The three original lines of each style, as saved by earlier builds.
    static let legacyBlurbs: [String] = [
        "Never stops bouncing.", "Races everyone to the slide.", "Always the first to zoom.",
        "Loves a quiet sit in the sun.", "Takes everything nice and slow.", "Hums softly to the flowers.",
        "Giggles at everything.", "Always up for a silly game.", "Dances when nobody is looking.",
        "Friendly with everyone.", "Happy to play or to rest.", "Likes a bit of everything.",
    ]

    /// Level-up lines (what a visitor says when the friendship reaches Pal / Friend / Best friend). Plain sentences; no placeholders.
    static let palLines: [String] = [
        "We are pals now!", "Hey pal, nice to meet you!", "Look at us, brand new pals!", "I think we are pals!", "Pals! I like the sound of that.",
        "Hello again, my new pal!", "You seem like a good pal.", "We could be pals, couldn't we?", "Pals sounds wonderful to me!", "I made a new pal today!",
        "Oh, I know you! You're my pal.", "Yay, a pal! Let's wiggle.", "Nice to see you, pal!", "You feel like sunshine, pal.", "Hi hi, pal of mine!",
        "Shall we be pals? Yes, please!", "That makes us pals, I think.", "I'll save you a spot, pal.", "A pal! I have a pal!", "Welcome, pal. Sit near me.",
        "We just clicked, pal.", "You make a very nice pal.", "I'm glad we're pals now.", "Pals share the nicest shade.", "Pals wave when they see each other.",
        "Wave back, we're pals!", "I'll wave first next time, pal.", "Let's be pals and look at clouds.", "Pals can bounce side by side.", "Hello, pal! Want to wander?",
        "I like having a pal around.", "What a lovely pal you are.", "Pal! You came back to see me.", "We've said hi, so we're pals.", "Our first day as pals!",
        "Being pals starts right here.", "You're my pal from now on.", "One small hop for a new pal.", "Come along, pal, the grass is nice.", "Pals count the ladybugs together.",
        "Pal, you have a lovely wobble.", "A wobbly hello to my pal!", "Wiggle wiggle, we're pals!", "I'm bouncing because we're pals.", "Let's find a sunny spot, pal.",
        "I'll show you my favourite bush, pal.", "Good to see you again, pal.", "You are a friendly one, pal.", "My very first pal today!", "I saved you a flower, pal.",
        "We belong on the same lawn.", "The park is nicer with a pal.", "A pal makes the grass greener.", "Two pals, one big lawn.", "Pals look out for the puddles.",
        "Let me introduce myself, pal.", "Can pals share a sunny rock?", "Pals hum a little tune.", "Hum with me, my new pal.", "I'll be your park pal.",
        "Pals say hello twice.", "Hello, hello, pal!", "I knew we'd be pals.", "You and me, pals.", "Pals are made right here.",
        "So glad I met you, pal.", "The slide looks better with a pal.", "A pal is a good thing to have.", "Pals wave with both arms.", "New pal, new adventures.",
        "I like how you bounce, pal.", "Pals sit close in the sun.", "I've got a good feeling, pal.", "Let's be pals until sunset.", "Pal, you have the nicest colour.",
        "This is the start of something nice.", "Let's tell the flowers we're pals!", "Hi pal! I'll follow you a little.", "The daisies saw us. We're pals!", "It's official, we're pals.",
        "Pal, you're easy to like.", "I'll call you my pal, okay?", "Pal alert! A nice one is here.", "My pal came to say hi.", "The breeze says we're pals.",
        "Let's take a pal-sized stroll.", "Pals spot the best cloud shapes.", "I'm a pal now, a real one.", "You're the pal I was hoping for.", "One pal, coming right up!",
        "Welcome to pal club, member two.", "Pal club has cushions. Come in.", "Nice wobble, pal. Do it again.", "Pals always get a friendly hop.", "Hop hop, a pal!",
        "Look, my pal brought sunshine.", "Pals give the best waves.", "A pal! I'm all squishy with joy.", "We'll be pals. I decided.",
        "I'm so happy I met you, pal.", "Pals first, then more fun!", "Let me wiggle for my new pal.", "Pals notice the little things.", "A pal for the pond walk!",
    ]
    static let friendLines: [String] = [
        "You are my friend!", "We're friends now, hooray!", "I'm so glad you're my friend.", "Friends! Real friends!", 
        "I have a friend. It's you!", "Friends hop together, you know.", "My friend is here, hooray!", "We're friends, and I'm bouncy about it.", "Look, my friend is waving!",
        "A friend! Let me tell the whole lawn.", "I'd save you a seat, friend.", "Friends share the shady spots.", "Friends like us stick together.", "I'm happy you're my friend.",
        "You're the friend I hoped for.", "Friend, you make the park brighter.", "Every friend needs a good wobble.", "I'll remember you, friend.", "Friends remember each other's names.",
        "I'll look for you every visit, friend.", "Friends make everything better.", "Our friendship is growing like a flower.", "This friendship feels sunny.", "Our friendship is warm and cozy.",
        "Friend of mine, come sit with me.", "You have a friend in me.", "You can always count on me, friend.", "My best wiggles are for my friends.", "Friends do big wobbles together.",
        "Friends watch the clouds drift by.", "Friend, let's race to the big tree!", "Let's go on a friend adventure.", "Friends bring out my best hops.", "I told the daisies about you.",
        "The flowers know we're friends.", "Even the ladybugs know we're friends.", "Friends! My favourite word today.", "I tell my friends everything.", "Friends make the sunniest days.",
        "You and me, friends for real.", "Tell me a secret, friend.", "Friends smile without a reason.", "I'm glad to call you a friend.", "My friend, my friend, my friend!",
        "Friendship suits you, friend.", "You're really good at being a friend.", "I'm a good friend, I promise.", "Friends cheer each other on.", "Let's be friends all season long.",
        "You make my wobble go wibble wobble.", "A good friend makes the lawn feel big.", "Friends sit close and hum.", "My friend is the nicest one here.", "We've got friend energy!",
        "Friendship looks great on us.", "Friends make room on the sunny rock.", "It's good to have a friend like you.", "You light up the whole park, friend.", "I'd follow you anywhere in the park.",
        "I'm proud to be your friend.", "You're my favourite kind of friend.", "A friend! I get to say hi every day.", "Let's share a sunbeam, friend.", "I'm hopping because you're my friend.",
        "Our friendship deserves a happy dance.", "My friend knows all the best spots.", "Friends find the softest grass.", "I like being your friend.", "We make good friends, don't we?",
        "Friends listen to the wind together.", "It's lovely having you as a friend.", "Friend, you're a treasure.", "You're a friend worth waiting for.", "Friend, your wobble is my favourite.",
        "The park is happier with you in it.", "Friends like us have the best days.", "We're friends! Tell the clouds.", "Kind friends make kind days.", "Thanks for being my friend.",
        "Thank you for staying, friend.", "Hello, friend of the sunny lawn!", "Friend, you make me feel springy.", "Friends share good news first.", "I'll share my best spot, friend.",
        "Friend! You're back! Hooray!", "I knew you'd be a great friend.", "I'm so lucky to have a friend like you.", "Friends help each other find shade.", "I picked a nice day to make a friend.",
        "Friend, my heart does a hop for you.", "A friend makes every hill smaller.", "Every friend adds a little glow.", "Our friendship is the best thing today.", "Friends say hello with a bounce.",
        "Let's be friends and stay curious.", "You're my bouncy, brilliant friend.", "Friends like to look at the stars.", "I hum your name, friend.", "My friend, the cloud-watcher!",
        "Let's make friend-sized memories.", "Friends make rainy days sunny.", "We went from pals to friends!", "We're more than pals now.", "Friends! A big step up from pals.",
        "Pal was nice, friend is better.",
    ]
    static let bestLines: [String] = [
        "Best friends forever!", "You're my very best friend!", "Best friends! I'm so happy.", "Best friend, best friend, best friend!", "I can't believe you're my best friend.",
        "We are best friends now!", "You're the best friend ever.", "Best friends are one in a jelly-million.", "Our best friendship is the sparkliest.", "Best friends know all the good spots.",
        "Best friends bounce in time together.", "I'd share my last sunbeam with you.", "Best friend, you're my favourite.", "You're my favourite wobble in the world.",
        "Nobody wobbles like my best friend.", "Best friends stay close, rain or shine.", "Best friends, now and always!", "We're a perfect pair, best friend.", "Best friends feel like home.",
        "I'm so lucky to have you.", "You're the best part of the park.", "Best friends make every day sparkle.", "You're my special friend, always.", "Best friends finish each other's hops.",
        "I'll always look for you first.", "My best friend has the softest wobble.", "Best friends: the best kind there is.", "You and me against the breeze!", "We make the best team, best friend.",
        "Best friends hum in harmony.", "Best friend, you make my day.", "It's just us, best friends and sunshine.", "Best friend! My heart is bouncing.", "My bestest friend in the whole park!",
        "The very best friend, that's you.", "I picked you, best friend.", "You're the best wobble-buddy.", "Best friends say hello to the sun together.", "Best friends never run out of hops.",
        "You're the sunshine of my park.", "Best friend, I'll save you the top spot.", "Best friends watch over each other.", "Best friends, best days.", "With you, every day is a good one.",
        "Best friend, you're simply the best.", "You're the friend my heart wanted.", "There's nobody I'd rather bounce with.", "Best friends share their favourite flowers.", "Best friend, you are a gift.",
        "My best friend makes me brave.", "Best friends make the biggest memories.", "You're my best, best, bestest friend.", "I tell the stars about my best friend.", "The stars know we're best friends.",
        "Best friends fit like puzzle pieces.", "You fit me like a cozy blanket.", "Best friend, let's never stop wobbling.", "This is the best friendship I know.", "You're everything a best friend should be.",
        "Best friends share the shade and the sun.", "I save my biggest bounce for you.", "My best friend knows my favourite song.", "Best friends make a little sunshine.", "We've grown into best friends!",
        "From pals to best friends, wow!", "A best friend! It's like a dream.", "It took a while, best friend, but here we are.", "You're the one I look for first.", "My best friend is the greatest.",
        "Best friends always come back.", "Best friend, you're my whole sky.", "Best friends wobble through anything.", "Best friends are the best, and so are you.", "Best friends have each other's backs.",
        "I'd cross the whole lawn for you.", "Best friend, thank you for everything.", "Best friends are rare and wonderful.", "You're a one-of-a-kind best friend.", "Best friends light up the dusk.",
        "You're my best friend, and that's that.", "Best friends forever and a day!", "My best friend is better than cake.", "You're sweeter than the sweetest peach.", "You're my honest-to-goodness best friend.",
        "No wobble is too far for a best friend.", "Best friend, you're brighter than the moon.", "We're the best friends this lawn has seen.", "You make my wiggle wiggle wider.", "Best friends know the way home.",
        "Best friend means you matter most.", "Best friends! I could burst!", "Best friend, let's watch the sunset.", "I'll hop beside you, best friend.", "You hold the biggest spot in my heart.",
        "Best friends keep each other warm.", "You are my best friend, and I'm yours.", "My best friend and I are inseparable.", "Nothing beats a best friend like you.", "The best friend a jelly could ask for.",
        "Best friends: that's us!", "You make the park feel like a hug.", "Best friend, let's keep making memories.", "Best friends bounce higher together.", "You're my best-ever, number-one friend.",
        "Together we're the happiest pair around.", "Best friends are the stars of the lawn.", "I'm yours, best friend, wobbles and all.", "Best friends see the good in everything.", "Best friend, my wiggle is all for you.",
    ]
}
