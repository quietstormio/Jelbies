//
//  PhotoAlbum.swift
//  Every photo is kept in the app's Documents/Photos (JPEG). The in-game album: a grid, a viewer with Share / Delete (no save-to-Photos button; the share sheet also excludes Save Image).
//  The main menu's Photos button shows it through StartFlow.albumView (registered at launch by PhotoAlbum.register()).
//

import SwiftUI
import ImageIO
import Observation

@MainActor
@Observable
final class PhotoAlbum {
    static let shared = PhotoAlbum()
    private(set) var items: [URL] = []          // newest first

    static var folder: URL { URL.documentsDirectory.appending(path: "Photos", directoryHint: .isDirectory) }

    init() { reload() }
    nonisolated deinit {}

    /// Main menu: Photos opens the album.
    static func register() { StartFlow.albumView = { AnyView(PhotoAlbumView(close: nil)) } }

    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        items = urls.filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Longest edge kept on disk. A full-screen capture is ~1300x2800; this keeps the album small without a visible loss.
    static let maxEdge: CGFloat = 2400

    /// The photo, scaled down (never up) so its longest edge is at most `maxEdge` pixels.
    static func capped(_ image: UIImage) -> UIImage {
        let px = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longest = max(px.width, px.height)
        guard longest > maxEdge else { return image }
        let k = maxEdge / longest
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        let size = CGSize(width: (px.width * k).rounded(), height: (px.height * k).rounded())
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// Saves into the in-game album. Nil when the photo could not be written (disk full, encode failure). The album is the player's own
    /// keepsakes, so the folder stays in the device backup.
    @discardableResult
    func add(_ image: UIImage) -> URL? {
        Self.lastAddOutOfSpace = false
        guard let data = Self.capped(image).jpegData(compressionQuality: 0.9) else { return nil }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss-SSS"; f.locale = Locale(identifier: "en_US_POSIX")
        let url = Self.folder.appending(path: "Jelmiko-\(f.string(from: Date())).jpg")
        do { try data.write(to: url, options: .atomic) } catch { Self.lastAddOutOfSpace = Self.isOutOfSpace(error); return nil }
        reload()
        return url
    }

    func delete(_ url: URL) { try? FileManager.default.removeItem(at: url); PhotoThumbs.cache.removeObject(forKey: url as NSURL); reload() }

    /// Only a real disk-full error (a Cocoa write error, an underlying POSIX ENOSPC) is called "out of space"; every other failure gets the generic line.
    static func isOutOfSpace(_ error: Error) -> Bool {
        let e = error as NSError
        if e.domain == NSCocoaErrorDomain, e.code == NSFileWriteOutOfSpaceError { return true }
        if e.domain == NSPOSIXErrorDomain, e.code == Int(ENOSPC) { return true }
        if let under = e.userInfo[NSUnderlyingErrorKey] as? Error { return isOutOfSpace(under) }
        return false
    }

    static let noSpaceMessage = "Not enough space to keep this photo. Free up some storage and try again."
    /// Why the last `add` failed: true only for a real disk-full error.
    nonisolated(unsafe) static var lastAddOutOfSpace = false
    /// What to say when `add` returned nil.
    static var addFailedMessage: String { lastAddOutOfSpace ? noSpaceMessage : failedMessage }
    static let failedMessage = "Couldn't save the photo. Try again."
}

enum PhotoThumbs {
    static let cache = NSCache<NSURL, UIImage>()
    static func image(_ url: URL, maxPixel: Int = 420) -> UIImage? {
        if let c = cache.object(forKey: url as NSURL) { return c }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        cache.setObject(img, forKey: url as NSURL)
        return img
    }
}

struct PhotoAlbumView: View {
    /// Close button for when the album is opened from inside the game; the main menu draws its own, so it passes nil.
    var close: (() -> Void)?
    /// In the game (not the main menu): the viewer offers "Hang on wall" / "Get a frame" (GameCare+WallEdit.swift).
    var wall: WallHangContext? = nil
    /// Empty album, opened from the game's picture-frame flow: "Open camera" closes the album and opens the room camera (nil: no button).
    var openCamera: (() -> Void)? = nil
    @State private var album = PhotoAlbum.shared
    @State private var viewing: URL?
    @State private var gridWidth: CGFloat = 0
    @State private var gridHeight: CGFloat = 0
    static let gap: CGFloat = 8, pad: CGFloat = 16

    /// How many thumbnails make a row: about one per 170 pt of the width, at least 2 and at most 6 (see `columns(width:height:photos:)` for the photo count and height rules). An iPhone upright gets 2, on its side 3 to 5; an iPad gets 4 to 6, so the
    /// thumbnails fill the page instead of sitting small in a corner.
    static func columns(forWidth w: CGFloat) -> Int { max(2, min(6, Int(((w - 2 * pad) / 170).rounded(.down)))) }

    /// The column count for the grid: `columns(forWidth:)`, held to the number of photos (so a few are shown big), but never fewer than it takes for one 3:4 thumbnail to be whole inside the visible grid height (`h`, the scroll area's height; the padding is taken off here). Unknown size (0): the width rule alone.
    static func columns(width w: CGFloat, height h: CGFloat, photos: Int) -> Int {
        let base = max(2, min(columns(forWidth: w), photos))
        guard w > 0, h > 2 * pad else { return base }
        let maxCellH = h - 2 * pad, inner = w - 2 * pad
        var n = base
        while n < 12, (inner - CGFloat(n - 1) * gap) / CGFloat(n) / 0.75 > maxCellH { n += 1 }
        return n
    }

    static func emptyMessage(forFrame: Bool) -> String { forFrame ? "Take a photo to put in your frame." : "Use the camera button in the room to take one." }

    var body: some View {
        ZStack {
            SK.cream.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text("Photos").font(SK.font(30, .black)).foregroundStyle(SK.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let close { GameCircleButton(systemName: "xmark", label: "Close album") { close() } }
                }
                .padding(.horizontal, 20).padding(.top, 10).padding(.trailing, close == nil ? 56 : 0)
                if album.items.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "camera").font(.system(size: 40, weight: .semibold)).foregroundStyle(SK.muted).accessibilityHidden(true)
                        Text("No photos yet").font(SK.font(20, .heavy)).foregroundStyle(SK.ink)
                        Text(PhotoAlbumView.emptyMessage(forFrame: openCamera != nil)).font(SK.font(15, .semibold)).foregroundStyle(SK.muted).multilineTextAlignment(.center)
                        if let openCamera {
                            Button { AudioHub.shared.uiTap(); openCamera() } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "camera.fill").font(.system(size: 18, weight: .heavy))
                                    Text("Open camera").font(SK.font(20, .heavy))
                                }
                                .foregroundStyle(.white).padding(.horizontal, 32).frame(minHeight: 52)
                                .background(Capsule().fill(SK.pinkStrong).shadow(color: SK.shadow.opacity(0.25), radius: 6, y: 3))
                            }
                            .buttonStyle(.plain).padding(.top, 10)
                            .accessibilityIdentifier("photo-open-camera")
                            .accessibilityHint("Closes the album and opens the camera in the room.")
                        }
                    }
                    .padding(30)
                    .accessibilityElement(children: .combine)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: Self.columns(width: gridWidth, height: gridHeight, photos: album.items.count)), spacing: Self.gap) {
                            ForEach(Array(album.items.enumerated()), id: \.element) { index, url in
                                Button { viewing = url } label: {
                                    Color.clear.aspectRatio(0.75, contentMode: .fit)
                                        .overlay { if let t = PhotoThumbs.image(url) { Image(uiImage: t).resizable().scaledToFill() } else { SK.card } }
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Photo")
                                .accessibilityIdentifier("photo-thumb-\(index)")
                            }
                        }
                        .padding(Self.pad)
                    }
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { gridWidth = $0.width; gridHeight = $0.height }
                }
            }
        }
        .onAppear { album.reload(); if DevArgs.enabled, UserDefaults.standard.integer(forKey: "AlbumViewFirst") != 0 { viewing = album.items.first } }          // (capture aid: -AlbumViewFirst 1)
        .fullScreenCover(item: $viewing) { url in PhotoViewer(url: url, wall: wall) { viewing = nil } }
        .accessibilityIdentifier("photo-album")
    }
}

extension URL: @retroactive Identifiable { public var id: String { absoluteString } }

/// One photo, large: Share, Delete (confirmed). `actions` is the row to extend (none is prominent yet).
private struct PhotoViewer: View {
    let url: URL
    var wall: WallHangContext? = nil
    var done: () -> Void
    @State private var confirmDelete = false

    var body: some View {
        let img = UIImage(contentsOfFile: url.path)
        ZStack {
            Color.black.ignoresSafeArea()
            if let img { Image(uiImage: img).resizable().scaledToFit().ignoresSafeArea(edges: .horizontal).accessibilityLabel("Photo") }
            VStack {
                HStack { Spacer(); GameCircleButton(systemName: "xmark", label: "Close photo") { done() } }
                Spacer()
                actions(img)
            }
            .padding(16)
        }
        .alert("Delete this photo?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { PhotoAlbum.shared.delete(url); done() }
            Button("Keep", role: .cancel) {}
        }
    }

    /// The button row under the photo. Add new buttons here.
    private func actions(_ img: UIImage?) -> some View {
        HStack(spacing: 10) {
            if let wall {          // the main (yellow) button: with no frame owned it leads to the Shop's frames
                PhotoActionButton(title: wall.owns ? "Hang on wall" : "Get a frame", symbol: wall.owns ? "photo.artframe" : "bag.fill", prominent: true) {
                    done()
                    if wall.owns { wall.hang(url) } else { wall.getFrame() }
                }
                .accessibilityHint(wall.owns ? "Hangs this photo on the wall in a frame you own." : "You have no picture frame yet. Opens the Shop on the picture frames.")
                .accessibilityIdentifier("photo-hang-on-wall")
            }
            if let img { GatedShareButton(image: img) }
            PhotoActionButton(title: "Delete", symbol: "trash", prominent: false) { confirmDelete = true }
        }
    }
}

struct PhotoActionLabel: View {
    let title: String, symbol: String, prominent: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 15, weight: .heavy))
            Text(title).font(SK.font(15, .heavy)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(SK.ink).padding(.horizontal, 14).frame(minHeight: 48)
        .background(Capsule().fill(prominent ? SK.honey : Color.white.opacity(0.92)).shadow(color: SK.shadow.opacity(0.25), radius: 4, y: 2))
    }
}

struct PhotoActionButton: View {
    let title: String, symbol: String, prominent: Bool
    let action: () -> Void
    var body: some View {
        Button { AudioHub.shared.uiTap(); action() } label: { PhotoActionLabel(title: title, symbol: symbol, prominent: prominent) }.buttonStyle(.plain)
    }
}
