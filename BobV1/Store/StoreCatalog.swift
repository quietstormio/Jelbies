//
//  StoreCatalog.swift
//  The store's goods as DATA: id, name, kind, price in Drops, perk, description. Drops are earned only (races now, more games later), never bought
//  with money, so there is no purchase code anywhere. Prices: a Puddle race pays 305 / 165 / 90, so about one race buys a treat, a day of play a big decor piece.
//
//  Kinds: food and treat (hand-held snacks fed from the inventory through the normal toss-into-the-mouth dining), supply (soaps and sprays used in
//  Clean), trick page (unlocks a voice trick), shoes (a wearable look, no speed effect), decor (part B: placeable room pieces Jellies play with; each
//  takes 1 or 2 of the room's `StoreTuning.roomCapacity` spots; Room/DecorModel.swift).
//

import Foundation

nonisolated enum StoreKind: String, CaseIterable, Codable, Sendable {
    case food, treat, drink, supply, trickPage, shoes, wear, decor, room
    /// A picture frame for the wall (Room/WallPicture.swift): bought once in the Shop's Rooms tab, hung from the Bag or the album.
    case wallFrame
    /// A hand-held toy used from Play (the bubble wand): bought once, kept, never used up (2026-11-02, Play toys).
    case toy
    var title: String {
        switch self {
        case .food: return "Food"; case .treat: return "Treats"; case .drink: return "Drinks"; case .supply: return "Care"; case .trickPage: return "Tricks"
        case .shoes: return "Shoes"; case .wear: return "Wear"; case .decor: return "Decor"; case .room: return "Rooms"; case .toy: return "Toys"; case .wallFrame: return "Picture Frames"
        }
    }
    var symbol: String {
        switch self {
        case .food: return "fork.knife"; case .treat: return "birthday.cake.fill"; case .drink: return "cup.and.saucer.fill"; case .supply: return "sparkles"; case .trickPage: return "book.fill"
        case .shoes: return "shoeprints.fill"; case .wear: return "crown.fill"; case .decor: return "chair.lounge.fill"; case .room: return "house.fill"; case .toy: return "wand.and.stars"; case .wallFrame: return "photo.artframe"
        }
    }
}

/// Where on the body a wearable goes (one look per slot per Jelly). Hats and headbands are `head`, glasses `face`, bow ties / scarves / medals `neck`,
/// mittens and wristbands `hands`, bibs / sashes / capes / tutus / backpacks `body`, shoes `feet`.
nonisolated enum WearSlot: String, CaseIterable, Codable, Sendable {
    case head, face, feet, neck, hands, body
    var title: String {
        switch self {
        case .head: return "Hats"; case .face: return "Faces"; case .feet: return "Shoes"; case .neck: return "Necks"; case .hands: return "Hands"; case .body: return "Bodies"
        }
    }
    var symbol: String {
        switch self {
        case .head: return "crown.fill"; case .face: return "eyeglasses"; case .feet: return "shoeprints.fill"; case .neck: return "bandage.fill"
        case .hands: return "hand.raised.fill"; case .body: return "tshirt.fill"
        }
    }
}

nonisolated enum StoreTuning {
    /// First open: one time, so the store is never empty-handed.
    /// Owner 12-03: new players start with 500 JellyCoins (was 350) "so they can afford starting clothes and a trick for the Jelly Show". Existing players get nothing extra.
    static let starterDrops = 500
    /// Decor: how many room spots the placed decor may use (a big piece takes 2).
    static let roomCapacity = 10
    /// The beanbag's modest room perk ("Cozy-lite"): while one is placed, attention (love) drains at this fraction. Like every slowing perk the strongest
    /// wins (it does not stack with the Cozy snack's x0.5), and it applies while the game runs, not to the time away.
    static let beanbagAttentionDrain = 0.85
    /// Rooms (bought once with earned Drops; the home room is free). A Puddle win pays 305, a Splash win 605, a Wave win 725 and a Tsunami win 910; adoption costs
    /// 600 (Classics) or 3,000 / 5,000 / 7,000 (+300 for a rare colour on a Classic). A room stays a real goal above a Jelbie: the Loft is about three Splash wins, the Cabin a few Tsunami wins (user 11-04).
    static let roomPrices: [RoomID: Int] = [.loft: 1500, .cabin: 2500]
}

nonisolated struct StoreItem: Identifiable, Sendable {
    let id: String
    let name: String
    let kind: StoreKind
    let price: Int
    let perk: PerkKind?
    let description: String
    /// SF Symbol for the card when no 3D thumbnail applies.
    let symbol: String
    /// Food / treat: the Consumable id it feeds.
    var food: String? = nil
    /// Trick page: the trick it unlocks.
    var trick: VoiceTrick? = nil
    /// Tricks and skills: for one Jelbie or for everyone.
    var scope: TrickScope? = nil
    /// Shoes (and later other wearables).
    var wear: WearLook? = nil
    /// Decor (part B): room units it takes.
    var roomUnits = 0
    /// A room to live in (Room/RoomDef.swift).
    var room: RoomID? = nil
    /// Bought once and kept (pages, wearables, rooms, every decor toy incl. the soccer net; furniture can still be bought again) as opposed to stacked and used up.
    var unique: Bool { kind == .trickPage || kind == .shoes || kind == .wear || kind == .room || kind == .toy || kind == .wallFrame || decor?.category == .toys }
    /// A picture frame: which one (the id is "frame-<WallFrame>").
    var wallFrame: WallFrame? { kind == .wallFrame ? WallFrame(rawValue: String(id.dropFirst(6))) : nil }
    /// A wearable that is earned, not sold (the winner medal): never listed in the shop.
    var awarded = false
    var isWearable: Bool { kind == .shoes || kind == .wear }
    /// Decor: the piece this is.
    var decor: DecorKind? { kind == .decor ? DecorKind(storeID: id) : nil }
}

nonisolated enum StoreCatalog {
    static let items: [StoreItem] = (base + batch2 + batch3 + batch4 + batch5).filter { !($0.decor?.isRetired ?? false) } + wearItems + roomItems + frameItems + food4Items + playToyItems + trickItems + [earsItem]

    /// Music Ears: the existing Ears feature, sold once for everyone (Audio/EarsListener.swift).
    static let earsItem = StoreItem(id: TrickCatalog.earsID, name: "Music Ears", kind: .trickPage, price: 150, perk: nil,
                                    description: "They dance to your music and react to claps and whistles. Uses the microphone while on.", symbol: "ear.fill", scope: .everyone)

    /// The tricks for sale (Store/TrickCatalog.swift): one card each, with its stars, price and scope.
    static let trickItems: [StoreItem] = TrickCatalog.forSale.map { d in
        StoreItem(id: d.id, name: d.name, kind: .trickPage, price: d.price, perk: nil,
                  description: d.scope == .everyone ? "Every Jelmiko learns \(d.name.lowercased()) at once, adopted ones too. Say it or pick it in the Jelly Show." : "One Jelmiko learns \(d.name.lowercased()). Say it or pick it in the Jelly Show.",
                  symbol: d.icon, trick: d.trick, scope: d.scope)
    }

    /// Hand-held Play toys (Toys/PlayToy.swift lists them for the picker). The balls are the existing decor toys; the wand is its own item.
    static let playToyItems: [StoreItem] = [
        StoreItem(id: "toy-bubbleWand", name: "Bubble Wand", kind: .toy, price: 40, perk: nil, description: "Blow a stream of bubbles for the Jelmiko to pop. Pick it from Play.", symbol: "wand.and.stars"),
    ]

    /// The rooms for sale (home is never sold).
    static let roomItems: [StoreItem] = [
        StoreItem(id: "room-loft", name: RoomCatalog.loft.title, kind: .room, price: StoreTuning.roomPrices[.loft] ?? 300, perk: nil, description: RoomCatalog.loft.blurb, symbol: "sun.max.fill", room: .loft),
        StoreItem(id: "room-cabin", name: RoomCatalog.cabin.title, kind: .room, price: StoreTuning.roomPrices[.cabin] ?? 400, perk: nil, description: RoomCatalog.cabin.blurb, symbol: "flame.fill", room: .cabin),
    ]

    /// The picture frames (the Shop's Rooms tab, group "Picture frames"): on the decor price ladder, the two plainest at the lowest step, Pastel a step up, Gold at the top.
    static let frameItems: [StoreItem] = [
        StoreItem(id: "frame-wood", name: WallFrame.wood.title, kind: .wallFrame, price: 45, perk: nil, description: "A warm wooden frame for a photo from your album. Hang it on the wall above the windows.", symbol: "photo.artframe"),
        StoreItem(id: "frame-white", name: WallFrame.white.title, kind: .wallFrame, price: 45, perk: nil, description: "A clean white frame with a thin inner edge, for a photo from your album.", symbol: "photo.artframe"),
        StoreItem(id: "frame-pastel", name: WallFrame.pastel.title, kind: .wallFrame, price: 70, perk: nil, description: "A soft, rounded pastel frame, as puffy as a cushion, for a photo from your album.", symbol: "photo.artframe"),
        StoreItem(id: "frame-gold", name: "Ornate Gold", kind: .wallFrame, price: 120, perk: nil, description: "An ornate golden frame with corner rosettes: a family portrait for the wall.", symbol: "photo.artframe"),
    ]

    /// The second batch of furniture and toys (prices and spots from the Blender exports' JSON).
    private static let batch2: [StoreItem] = [
        (DecorKind.loveseat, 120, "sofa.fill"), (.petbed, 90, "bed.double.fill"), (.pouf, 40, "circle.circle.fill"), (.rockingchair, 80, "chair.fill"),
        (.armchair, 70, "chair.lounge.fill"), (.swing, 100, "figure.play"), (.diningset, 85, "fork.knife"), (.bookshelf, 65, "books.vertical.fill"),
        (.wardrobe, 75, "cabinet.fill"), (.divider, 60, "rectangle.split.3x1.fill"), (.floorlamp, 55, "lamp.floor.fill"), (.slide, 110, "arrow.down.right.circle.fill"),
        (.monstera, 70, "leaf.fill"), (.duck, 25, "bird.fill"), (.blocks, 35, "cube.fill"), (.spintop, 30, "tornado"), (.toycar, 50, "car.fill"),
        (.yarnball, 25, "scribble.variable"), (.drum, 45, "drum.fill"),
        // soccer (2026-10-20, replaces the football): the ball and the mini goal
        (.soccerball, 35, "soccerball"), (.minigoal, 70, "sportscourt.fill"),
    ].map { StoreItem(id: $0.0.storeID, name: $0.0.title, kind: .decor, price: $0.1, perk: nil, description: $0.0.use, symbol: $0.2, roomUnits: $0.0.spec.units) }

    private static let base: [StoreItem] = [
        // food (hand-held, tossed into his mouth). Berries and pizza are the everyday basics: cheap, with a small perk and small condition gains (berries Tidy, pizza Bouncy).
        StoreItem(id: "berries", name: "Berries", kind: .food, price: 4, perk: .tidy, description: "Sweet and simple. Lint comes back slower for 6 hours.", symbol: "circle.hexagongrid.fill", food: "berries"),
        StoreItem(id: "pizza", name: "Pizza", kind: .food, price: 8, perk: .bouncy, description: "A cheesy slice. More bouncing for an hour.", symbol: "triangle.fill", food: "pizza"),
        StoreItem(id: "nuggets", name: "Chicken Nuggets", kind: .food, price: 12, perk: .fullBelly, description: "Crispy and filling. Hunger falls slower for 4 hours.", symbol: "fork.knife", food: "nuggets"),
        StoreItem(id: "fries", name: "Fries", kind: .food, price: 10, perk: .bouncy, description: "Salty and fun. More bouncing for an hour.", symbol: "fork.knife", food: "fries"),
        StoreItem(id: "sushi", name: "Sushi Roll", kind: .food, price: 18, perk: .cozy, description: "Calm and cosy. Stays happy longer for 4 hours.", symbol: "fork.knife", food: "sushi"),
        StoreItem(id: "sandwich", name: "Sandwich", kind: .food, price: 14, perk: .focus, description: "Brain food. Fewer stumbles in the next Jelly Race.", symbol: "fork.knife", food: "sandwich"),
        StoreItem(id: "minipizza", name: "Mini Pizza", kind: .food, price: 14, perk: .social, description: "Share the slices. Plays with the others more for an hour.", symbol: "fork.knife", food: "minipizza"),
        StoreItem(id: "taco", name: "Taco", kind: .food, price: 15, perk: .zoomies, description: "Spicy! Zoomies now and a quicker next Jelly Race.", symbol: "fork.knife", food: "taco"),
        // treats
        StoreItem(id: "donut", name: "Donut", kind: .treat, price: 14, perk: .zoomies, description: "Sugar rush! Zoomies now and a quicker next Jelly Race.", symbol: "birthday.cake.fill", food: "donut"),
        StoreItem(id: "popsicle", name: "Ice Pop", kind: .treat, price: 12, perk: .cozy, description: "Cool and calm. Stays happy longer for 4 hours.", symbol: "birthday.cake.fill", food: "popsicle"),
        StoreItem(id: "onigiri", name: "Onigiri", kind: .treat, price: 12, perk: .fullBelly, description: "A rice ball. Hunger falls slower for 4 hours.", symbol: "birthday.cake.fill", food: "onigiri"),
        StoreItem(id: "cookie", name: "Bedtime Cookie", kind: .treat, price: 10, perk: .bedtime, description: "Naps last longer and needs fall more slowly while asleep. Lasts 8 hours.", symbol: "moon.zzz.fill", food: "cookie"),
        // care supplies: the five soaps (the Lint-guard spray was retired 2026-11-17: owned sprays became Mint soap bars, StoreBook+RetiredSupplies.swift)
        StoreItem(id: "lavender", name: "Lavender Soap", kind: .supply, price: 20, perk: .shine, description: "Lavender scent, purple foam. The shine after a bath lasts much longer (12 hours).", symbol: "sparkles"),
        // soaps (2026-11-17): picked before a bath (Bath/Soaps.swift); one bar is used up by a finished bath. The Jelly soap is free and always there.
        StoreItem(id: "mintsoap", name: "Mint Soap", kind: .supply, price: 25, perk: .fresh, description: "Mint scent, green foam. Stays clean about 50% longer after the bath.", symbol: "leaf.fill"),
        StoreItem(id: "berrysoap", name: "Berry Soap", kind: .supply, price: 18, perk: .bubbly, description: "Berry scent, pink foam. Extra bubbles, a few hearts and a little love in the bath.", symbol: "bubbles.and.sparkles.fill"),
        StoreItem(id: "honeysoap", name: "Honey Soap", kind: .supply, price: 22, perk: .snuggly, description: "Honey scent, golden foam. Love goes down half as fast for 6 hours after the bath, so less cuddling is needed.", symbol: "heart.circle.fill"),
        StoreItem(id: "chamomilesoap", name: "Chamomile Soap", kind: .supply, price: 22, perk: .cozy, description: "Chamomile scent, cream foam. Cosy for 4 hours: love goes down half as fast and hunger and thirst a little slower.", symbol: "moon.zzz.fill"),
        // decor (placed in the room; Jellies play with it; a big piece takes 2 of the 10 spots)
        StoreItem(id: "decor-cushion", name: "Floor Cushion", kind: .decor, price: 25, perk: nil, description: DecorKind.cushion.use, symbol: "square.fill", roomUnits: 1),
        StoreItem(id: "decor-ball", name: "Bouncy Ball", kind: .decor, price: 30, perk: nil, description: DecorKind.ball.use, symbol: "circle.fill", roomUnits: 1),
        StoreItem(id: "decor-rug", name: "Small Rug", kind: .decor, price: 30, perk: nil, description: DecorKind.rug.use, symbol: "oval.fill", roomUnits: 1),
        StoreItem(id: "decor-plant", name: "Potted Plant", kind: .decor, price: 35, perk: nil, description: DecorKind.plant.use, symbol: "leaf.fill", roomUnits: 1),
        StoreItem(id: "decor-nightlight", name: "Night Light", kind: .decor, price: 45, perk: nil, description: DecorKind.nightlight.use, symbol: "moon.stars.fill", roomUnits: 1),
        StoreItem(id: "decor-toybox", name: "Toy Box", kind: .decor, price: 55, perk: nil, description: DecorKind.toybox.use, symbol: "shippingbox.fill", roomUnits: 1),
        StoreItem(id: "decor-beanbag", name: "Beanbag", kind: .decor, price: 70, perk: nil, description: DecorKind.beanbag.use, symbol: "chair.lounge.fill", roomUnits: 2),
        StoreItem(id: "decor-bouncymat", name: "Trampoline Pad", kind: .decor, price: 90, perk: nil, description: DecorKind.bouncymat.use, symbol: "arrow.up.circle.fill", roomUnits: 2),
    ]

    static func item(_ id: String) -> StoreItem? { items.first { $0.id == id } }
    /// The store item of a wearable look.
    static func item(wearing look: WearLook) -> StoreItem? { items.first { $0.wear == look } }
    static func items(_ k: StoreKind) -> [StoreItem] { items.filter { $0.kind == k } }
    /// The decor of one Shop / Bag tab (furniture or toys).
    static func decorItems(_ c: DecorKind.Category) -> [StoreItem] { items.filter { $0.decor?.category == c } }
    /// Every wearable, built from the Blender art table (WearGenerated.swift): shoes keep their original ids, the rest are `wear-<art id>`.
    /// The winner medal is awarded for a first place on the Circuit and never sold.
    /// Looks taken out of the shop (`WearLook.unlisted`) are not sold; a save that owns one is refunded once (StoreBook.refundUnlisted).
    static let wearItems: [StoreItem] = WearGenerated.rows.filter { !WearLook.unlisted.contains($0.look) && !WearLook.retired.contains($0.look) }.map { r in
        StoreItem(id: r.storeID, name: r.title, kind: r.slot == .feet ? .shoes : .wear, price: r.price, perk: nil, description: WearInfo.blurb(r),
                  symbol: r.slot.symbol, wear: r.look, awarded: r.look == .medalGold)
    }

    /// Tabs the store shows (a kind with no items stays hidden).
    static var tabs: [StoreKind] { StoreKind.allCases.filter { !items($0).isEmpty } }
    /// The item that feeds consumable `id`.
    static func item(forFood id: String) -> StoreItem? { items.first { $0.food == id } }
}
