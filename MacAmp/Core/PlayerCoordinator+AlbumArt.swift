import Cocoa

/// Album Art, a General Purpose plug-in (off by default, like the 2.x Album Art plug-ins): the playing track's cover in a
/// GEN.BMP frame that docks like the other windows. Frame kept in windowPositions["albumArt"]. Not on the clutterbar's
/// "I", which is File Info in 2.95.
extension PlayerCoordinator {
    /// The window's title and its item in the Winamp main menu and the menu bar's Window menu
    static let albumArtTitle = "Album Art"

    @objc public func handleToggleAlbumArt() {
        if isWindowOnScreen(albumArtWindow) { hideAlbumArtWindow() } else { showAlbumArtWindow() }
    }

    func showAlbumArtWindow() {
        guard persistence.state.albumArtEnabled else { return }
        let window = albumArtWindow ?? makeAlbumArtWindow()
        albumArtWindow = window
        window.level = persistence.state.isAlwaysOnTop ? .floating : .normal
        albumArtView?.needsDisplay = true
        window.makeKeyAndOrderFront(nil)
        persistence.state.isAlbumArtVisible = true
        persistence.scheduleSave()
        refreshAlbumArt()
    }

    func hideAlbumArtWindow() {
        saveAuxFrame(albumArtWindow, WindowID.albumArt.rawValue)
        albumArtWindow?.orderOut(nil)
        albumArtView?.clearCover()
        persistence.state.isAlbumArtVisible = false
        persistence.scheduleSave()
    }

    /// Plug-in switched off in Preferences: the window goes and the menu item with it
    func setAlbumArtEnabled(_ enabled: Bool) {
        if !enabled, let window = albumArtWindow {
            hiddenByMinimize.removeAll { $0 === window }
            hideAlbumArtWindow()
        }
        persistence.state.albumArtEnabled = enabled
        persistence.scheduleSave()
    }

    /// After a track loads: the new cover, read off the main thread; nothing while the window is closed
    func refreshAlbumArt() {
        guard let window = albumArtWindow, window.isVisible, let view = albumArtView else { return }
        guard let url = playlist.currentTrack?.url else { view.clearCover(); return }
        view.loadCover(for: url)
    }

    private var albumArtView: AlbumArtView? {
        (albumArtWindow?.contentView as? GenWindowFrameView)?.subviews.compactMap { $0 as? AlbumArtView }.first
    }

    /// Winamp's column width; this height leaves the picture about square inside the frame
    static let albumArtHeight: CGFloat = 290

    private func makeAlbumArtWindow() -> WinampWindow {
        let rect = auxWindowRect(WindowID.albumArt.rawValue, size: GenWindowFrameView.snappedSize(NSSize(width: AppConstants.Window.width, height: Self.albumArtHeight)))
        let window = WinampWindow(windowID: .albumArt, contentRect: rect)
        let frame = GenWindowFrameView(title: Self.albumArtTitle, content: AlbumArtView())
        frame.onClose = { [weak self] in self?.hideAlbumArtWindow() }
        frame.onResized = { [weak self] _ in self?.saveAuxFrame(self?.albumArtWindow, WindowID.albumArt.rawValue) }
        window.contentView = frame
        window.updateContentScale(windowManager.scale(for: .albumArt))
        return window
    }
}

/// Where a track's cover comes from, in this order: the picture in the file's tags, an image file in its folder
/// (folder.jpg, cover.jpg...); for a Subsonic / media server track a downloaded copy's tags, else the server's cover
enum AlbumArt {
    static let folderNames = ["folder", "cover", "front", "album", "albumart", "albumartsmall"]
    static let imageExtensions = ["jpg", "jpeg", "png"]

    // Now Playing and the artwork window ask for the same cover on a track change.
    @MainActor private static var pending: (url: URL, task: Task<Data?, Never>)?

    @MainActor static func invalidate() { pending = nil }

    @MainActor static func trackCover(for url: URL) async -> Data? {
        if let pending, pending.url == url { return await pending.task.value }
        let task = Task {
            url.isPluginEntry ? await PlayerCoordinator.shared.generalPlugins.cover(for: url) : await imageData(for: url)
        }
        pending = (url, task)
        let data = await task.value
        if pending?.task == task { pending = nil }
        return data
    }

    /// The picture's bytes (an NSImage is made from them on the main thread)
    static func imageData(for url: URL) async -> Data? {
        if RemoteTrack.isTrack(url) {
            if let file = RemoteTrack.cacheFile(for: url), FileManager.default.fileExists(atPath: file.path), let art = await embedded(file) { return art }
            return UPnP.isTrack(url) ? (try? await UPnP.albumArt(for: url)) ?? nil : (try? await Subsonic.coverArt(for: url)) ?? nil
        }
        guard url.isFileURL else { return nil } // radio
        let file = url.withoutPlaybackRange
        if let art = await embedded(file) { return art }
        return folderImage(in: file.deletingLastPathComponent())
    }

    static func embedded(_ file: URL) async -> Data? {
        guard let data = await AudioMetadataService.shared.readMetadata(from: file).artwork?.imageData, !data.isEmpty else { return nil }
        return data
    }

    static func folderImage(in folder: URL) -> Data? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let byName = Dictionary(files.map { ($0.lastPathComponent.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        for name in folderNames {
            for ext in imageExtensions {
                if let file = byName["\(name).\(ext)"], let data = try? Data(contentsOf: file) { return data }
            }
        }
        return nil
    }
}

/// The cover fitted into the window on the skin's list background (GENEX), or "No album art"
final class AlbumArtView: NSView {
    private var request: Task<Void, Never>?
    private var encoded: Data?
    private(set) var image: NSImage? {
        // Clearing a hidden window must not render the placeholder into its backing store.
        didSet { if window?.isVisible == true { needsDisplay = true } }
    }
    private var decodedPixels = 0

    func clearCover() {
        request?.cancel()
        request = nil
        encoded = nil
        image = nil
        decodedPixels = 0
    }

    func loadCover(for url: URL) {
        request?.cancel()
        request = Task {
            let data = await AlbumArt.trackCover(for: url)
            guard !Task.isCancelled, PlayerCoordinator.shared.playlist.currentTrack?.url == url else { return }
            setCover(data)
        }
    }

    func setCover(_ data: Data?) {
        encoded = data
        decodedPixels = 0
        image = nil
        updateResolution()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    private func updateResolution() {
        guard let encoded else { return }
        let pixels = convertToBacking(bounds).size
        let limit = max(1, Int(max(pixels.width, pixels.height).rounded(.up)))
        guard limit > decodedPixels else { return }
        // Round up to avoid decoding on every pixel of a live resize.
        decodedPixels = ((limit + 255) / 256) * 256
        // JPEG supports reduced-resolution decoding. Keep AppKit's lazy path for PNG and animated covers.
        if encoded.starts(with: [0xff, 0xd8]), let source = CGImageSourceCreateWithData(encoded as CFData, nil),
           CGImageSourceGetCount(source) == 1,
           let cover = CGImageSourceCreateThumbnailAtIndex(source, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceCreateThumbnailWithTransform: true,
               kCGImageSourceThumbnailMaxPixelSize: decodedPixels
           ] as CFDictionary) {
            image = NSImage(cgImage: cover, size: .zero)
        } else {
            image = NSImage(data: encoded)
            self.encoded = nil
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        updateResolution()
        let theme = GenexTheme.current
        theme.ns(.itemBackground).setFill()
        bounds.fill()
        guard let image, image.size.width > 0, image.size.height > 0 else {
            let text = NSAttributedString(string: "No album art", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: theme.ns(.itemForeground)])
            let size = text.size()
            text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
            return
        }
        let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
    }
}
