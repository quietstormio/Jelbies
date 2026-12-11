//
//  WardrobeRowsUI.swift
//  wardrobe-redesign-r1: the pieces the Bag's Wear tab and the Jelly Show's Dress up share. A filter bar (at most five chips, the Shop's chip look), the saved looks row, and the
//  rows (smart row, one sideways row per style, a closed "More"). The tiles themselves are each screen's own (the Bag's carry Wear / Sell, Dress up's are its picture cards).
//

import SwiftUI

/// Filter chips: All, Hats, Faces, Shoes, Clothes (the ones with goods). The same capsule as the Shop's slot chips; the row scrolls when it does not fit (a small phone, a narrow column).
struct WardrobeFilterBar: View {
    /// iPad Dress up: the chips wrap onto more lines and are all whole, instead of one sideways-scrolling row (false = every other place).
    var wrap = false
    @Binding var filter: WardrobeFilter
    var available: [WardrobeFilter]
    var idPrefix: String
    var body: some View {
        if wrap {
            FlowLayout(spacing: Space.chipGap) {
                ForEach(available, id: \.rawValue) { f in
                    let on = filter == f
                    Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.12)) { filter = f } } label: {
                        HStack(spacing: 5) {
                            Image(systemName: f.symbol).font(.system(size: wrap ? 14 : 12, weight: .heavy))
                            Text(f.title).font(SK.font(wrap ? 15 : 13, .heavy))
                        }
                        .foregroundStyle(SK.ink).padding(.horizontal, 12).frame(minHeight: Space.tapMin)
                        .background(Capsule().fill(on ? SK.honey : Color.white.opacity(0.8)))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("\(idPrefix)\(f.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 2)
            .accessibilityIdentifier("\(idPrefix)chips")
        } else {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.chipGap) {
                ForEach(available, id: \.rawValue) { f in
                    let on = filter == f
                    Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.12)) { filter = f } } label: {
                        HStack(spacing: 5) {
                            Image(systemName: f.symbol).font(.system(size: wrap ? 14 : 12, weight: .heavy))
                            Text(f.title).font(SK.font(wrap ? 15 : 13, .heavy))
                        }
                        .foregroundStyle(SK.ink).padding(.horizontal, 12).frame(minHeight: Space.tapMin)
                        .background(Capsule().fill(on ? SK.honey : Color.white.opacity(0.8)))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("\(idPrefix)\(f.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 2)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollEdgeFade()
        .frame(minHeight: Space.tapMin)
        .accessibilityIdentifier("\(idPrefix)chips")
        }
    }
}

/// The rows of a wardrobe: each section a heading and ONE sideways-scrolling row of tiles; "More" is a closed fold at the bottom.
struct WardrobeRows<Tile: View>: View {
    var sections: [WardrobeSection]
    var more: WardrobeSection?
    @Binding var moreOpen: Bool
    var headingColor: Color
    var idPrefix: String
    /// iPad Dress up: each style is a wrapping grid of `count` columns of `card`-wide tiles that fills the width, not one sideways row (nil = the sideways rows every other place uses).
    var wrap: (count: Int, card: CGFloat)? = nil
    @ViewBuilder var tile: (WearLook) -> Tile
    var body: some View {
        VStack(alignment: .leading, spacing: Space.groupTight) {
            ForEach(sections) { s in
                VStack(alignment: .leading, spacing: Space.rowTight) {
                    Text(s.title).font(SK.font(17, .black)).foregroundStyle(headingColor).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("\(idPrefix)row-\(s.id)")
                    row(s)
                }
            }
            if let more {
                VStack(alignment: .leading, spacing: Space.rowTight) {
                    Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.15)) { moreOpen.toggle() } } label: {
                        HStack(spacing: 6) {
                            Text("More").font(SK.font(17, .black))
                            Text("\(more.looks.count)").font(SK.font(13, .heavy)).opacity(0.7)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .heavy)).rotationEffect(.degrees(moreOpen ? 90 : 0))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(headingColor).frame(minHeight: Space.tapMin).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityValue(moreOpen ? "open" : "closed").accessibilityIdentifier("\(idPrefix)more-toggle")
                    if moreOpen { row(more) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private func row(_ s: WardrobeSection) -> some View {
        if let wrap {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(wrap.card), spacing: Space.row), count: wrap.count), alignment: .leading, spacing: Space.row) {
                ForEach(s.looks, id: \.rawValue) { tile($0) }
            }
            .padding(.horizontal, 2).padding(.vertical, 4)
            .accessibilityIdentifier("\(idPrefix)scroll-\(s.id)")
        } else {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: Space.row) {
                ForEach(s.looks, id: \.rawValue) { tile($0) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2).padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("\(idPrefix)scroll-\(s.id)")
        }
    }
}

/// Saved looks: a "Saved looks" heading with "Save look" and "Edit", one sideways row of look tiles. Tap wears the look; a long press (or Edit) renames or deletes it.
/// A piece that cannot be worn is skipped and the row says "1 piece missing".
struct SavedLooksRow: View {
    let care: GameCare
    var who: Int
    var headingColor: Color
    var idPrefix: String
    var onApplied: () -> Void = {}
    /// A short phone (the Bag): the heading is a small caption over ONE row (Save look, Edit, then the look tiles), so the clothing below gets the height.
    var compactRow = false
    @State private var editing = false
    @State private var renaming: SavedLook?
    @State private var nameText = ""
    @State private var note: String?
    @State private var noteTask: Task<Void, Never>?
    private var book: StoreBook { care.store }
    private var canSave: Bool { book.looks.count < StoreBook.maxLooks && !book.outfit(who).isEmpty }
    private static let tileW: CGFloat = 104

    var body: some View {
        let looks = book.looks
        VStack(alignment: .leading, spacing: compactRow ? 2 : Space.rowTight) {
            if compactRow {
                Text("Saved looks").font(SK.font(15, .black)).foregroundStyle(headingColor).accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .center, spacing: Space.chipGap) {
                        pill("Save look", on: false, id: "save") { save() }.disabled(!canSave).opacity(canSave ? 1 : 0.5)
                        if !looks.isEmpty { pill(editing ? "Done" : "Edit", on: editing, id: "edit") { editing.toggle() } }
                        ForEach(looks) { tile($0) }
                    }
                    .padding(.horizontal, 2)
                }
                .scrollBounceBehavior(.basedOnSize).scrollEdgeFade()
                .accessibilityIdentifier("\(idPrefix)looks-row")
            } else {
            HStack(spacing: Space.chipGap) {
                Text("Saved looks").font(SK.font(17, .black)).foregroundStyle(headingColor).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.rowTight)
                if !looks.isEmpty { pill(editing ? "Done" : "Edit", on: editing, id: "edit") { editing.toggle() } }
                pill("Save look", on: false, id: "save") { save() }.disabled(!canSave).opacity(canSave ? 1 : 0.5)
            }
            if !looks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: Space.row) { ForEach(looks) { tile($0) } }
                        .padding(.horizontal, 2).padding(.vertical, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityIdentifier("\(idPrefix)looks-row")
            }
            }
            if let note {
                Text(note).font(SK.font(13, .heavy)).foregroundStyle(SK.ink).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(SK.honey.opacity(0.9))).accessibilityIdentifier("\(idPrefix)looks-note")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: who) { _, _ in note = nil }
        .fullScreenCover(isPresented: Binding(get: { renaming != nil }, set: { if !$0 { endRename() } })) {
            NameLookCard(name: $nameText, idPrefix: idPrefix,
                         save: { if let r = renaming { book.renameLook(r.id, to: nameText) }; endRename() },
                         cancel: { endRename() })
                .presentationBackground(.clear)
        }
    }

    private func pill(_ title: String, on: Bool, id: String, _ action: @escaping () -> Void) -> some View {
        Button { AudioHub.shared.uiTap(); action() } label: {
            Text(title).font(SK.font(13, .heavy)).foregroundStyle(SK.ink).padding(.horizontal, 14).frame(minHeight: Space.chipH)
                .background(Capsule().fill(on ? SK.honey : Color.white.opacity(0.85))).frame(minHeight: Space.tapMin).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("\(idPrefix)looks-\(id)")
    }

    private func tile(_ l: SavedLook) -> some View {
        let pieces = l.looks
        return ZStack(alignment: .topTrailing) {
            Button {
                AudioHub.shared.uiTap()
                if editing { beginRename(l); return }
                let r = book.apply(l, to: who)
                if r.applied { AudioHub.shared.play(.shoeOn); care.jelly(who)?.stats.nudge([.cool: 0.02]); onApplied() }
                show(r.note)
            } label: {
                VStack(spacing: 6) {
                    HStack(spacing: 2) {
                        ForEach(Array(pieces.prefix(4)), id: \.rawValue) { p in
                            if let item = StoreCatalog.item(wearing: p) { ItemArt(item: item, size: 24) }
                        }
                        if pieces.isEmpty { Image(systemName: "hanger").font(.system(size: 18, weight: .heavy)).foregroundStyle(SK.ink.opacity(0.6)).frame(height: 24) }
                    }
                    .frame(height: 26)
                    Text(l.name).font(SK.font(13, .black)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 8).frame(width: Self.tileW, height: 64)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(editing ? SK.honey : Color.clear, lineWidth: 2))
                .frame(minHeight: Space.tapMin).contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(l.name), \(pieces.map(\.title).joined(separator: ", "))")
            .accessibilityHint(editing ? "Rename" : "Wears this look")
            .accessibilityIdentifier("\(idPrefix)look-\(l.id)")
            .contextMenu {
                Button { beginRename(l) } label: { Label("Rename", systemImage: "pencil") }
                Button(role: .destructive) { withAnimation { book.deleteLook(l.id) } } label: { Label("Delete", systemImage: "trash") }
            }
            if editing {
                Button { AudioHub.shared.uiTap(); withAnimation { book.deleteLook(l.id) } } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .black)).foregroundStyle(.white).frame(width: 24, height: 24).background(Circle().fill(SK.pinkStrong))
                        .frame(width: Space.tapMin, height: Space.tapMin).contentShape(Rectangle())
                }
                .buttonStyle(.plain).offset(x: 10, y: -10).accessibilityLabel("Delete \(l.name)").accessibilityIdentifier("\(idPrefix)look-delete-\(l.id)")
            }
        }
        .padding(.top, editing ? 6 : 0).padding(.trailing, editing ? 6 : 0)
    }

    /// Opens the naming card at once (no slide-up: it is a card over the screen, like the other confirm cards).
    private func beginRename(_ l: SavedLook) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { nameText = l.name; renaming = l }
    }
    private func endRename() {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { renaming = nil }
    }
    private func save() {
        guard canSave else { return }
        if case .saved = book.saveLook(of: who) { AudioHub.shared.uiConfirm() }
    }
    private func show(_ text: String?) {
        noteTask?.cancel(); note = text
        guard text != nil else { return }
        noteTask = Task { try? await Task.sleep(nanoseconds: 4_000_000_000); if !Task.isCancelled { note = nil } }
    }
}


/// "Name this look": the game's cream confirm card over a dimmed screen (as the "Go home?" card), not the see-through system alert. The card sits in the room above the keyboard
/// (the keyboard shrinks the area the card is centred in), so the field and Save stay in view upright and sideways. A tap on the dim is Cancel.
private struct NameLookCard: View {
    @Binding var name: String
    var idPrefix: String
    var save: () -> Void
    var cancel: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.verticalSizeClass) private var vsc

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { AudioHub.shared.uiTap(); cancel() }
                .accessibilityHidden(true).accessibilityIdentifier("name-look-dim")
            ScrollView {
                VStack(spacing: vsc == .compact ? 8 : 14) {
                    Text("Name this look").font(SK.font(22, .black)).foregroundStyle(SK.ink).accessibilityAddTraits(.isHeader)
                    TextField("Look name", text: $name)
                        .font(SK.font(18, .bold)).foregroundStyle(SK.ink)
                        .focused($focused).submitLabel(.done).onSubmit { AudioHub.shared.uiTap(); save() }
                        .padding(.horizontal, 16).frame(minHeight: 48)
                        .background(Capsule().fill(Color.white))
                        .overlay(Capsule().strokeBorder(Color(hex: 0x4D331F).opacity(0.12), lineWidth: 1))
                        .accessibilityIdentifier("\(idPrefix)look-name-field")
                    HStack(spacing: 10) {
                        Button { AudioHub.shared.uiTap(); cancel() } label: {
                            Text("Cancel").font(SK.font(17, .heavy)).foregroundStyle(SK.ink).frame(maxWidth: .infinity).frame(minHeight: 44)
                                .background(Capsule().fill(Color.white)).overlay(Capsule().strokeBorder(Color(hex: 0x4D331F).opacity(0.18), lineWidth: 1)).contentShape(Capsule())
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("\(idPrefix)look-name-cancel")
                        Button { AudioHub.shared.uiTap(); save() } label: {
                            Text("Save").font(SK.font(17, .heavy)).foregroundStyle(SK.ink).frame(maxWidth: .infinity).frame(minHeight: 44)
                                .background(Capsule().fill(SK.honey)).contentShape(Capsule())
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("\(idPrefix)look-name-save")
                    }
                }
                .padding(vsc == .compact ? 14 : 20)
                .frame(maxWidth: 340)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(hex: 0xFFFDF8))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color(hex: 0x4D331F).opacity(0.10), lineWidth: 1))
                        .shadow(color: Color(hex: 0x5A3A2A).opacity(0.3), radius: 10, y: 4)
                )
                .padding(vsc == .compact ? 12 : 24)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .contain).accessibilityIdentifier("name-look-card")
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center)
        }
        .onAppear { focused = true }
    }
}
