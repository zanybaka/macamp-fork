import Foundation
import CoreGraphics
import AppKit

/// Scrolling text display for current track title and system messages.
/// Renders using TEXT.BMP (5x6 bitmap font).
/// When text exceeds marquee width (152px), it pauses for 2.5s at start,
/// then smoothly scrolls at 2px per tick (0.12s interval) as "title  ***  title", like Winamp / Webamp.
///
/// The scroll timer only exists while it is needed: text wider than the marquee, scrolling enabled,
/// and `isScrollingActive` (window visible; it scrolls in any player state, as in Winamp). Otherwise the marquee costs no CPU.
public class MarqueeView: WinampControlView {
    /// Persistent song title or default text.
    public var text: String = "MACAMP \(AppConstants.App.version)" {
        didSet {
            if temporaryMessage == nil {
                currentDisplayText = text
                resetScroll()
                needsDisplay = true
            }
        }
    }
    
    /// Currently displayed text in ticker (temporary status message or song title).
    public private(set) var currentDisplayText: String = "MACAMP \(AppConstants.App.version)"
    
    /// Set by PlayerCoordinator: false when the window is hidden, minimized or covered.
    public var isScrollingActive: Bool = true {
        didSet { if oldValue != isScrollingActive { updateScrollTimer() } }
    }
    
    /// Text width cache, keyed on everything the width depends on
    private var cachedWidthKey: String?
    private var cachedWidth: CGFloat = 0
    private var cachedLoopWidth: CGFloat = 0
    
    private var temporaryMessage: String?
    private var temporaryTimer: Timer?
    var scrollOffset: CGFloat = 0.0
    private var scrollTimer: Timer?
    private var pauseTicksRemaining: Int = Int(AppConstants.Marquee.pauseDuration / AppConstants.Marquee.scrollInterval)
    
    public init() {
        super.init(frame: MarqueeView.preferredFrame)
        updateScrollTimer()
    }
    
    /// Bitmap font: the 6 px text row. TrueType: the taller LCD box, so letters aren't cut.
    public static var preferredFrame: NSRect {
        PersistenceManager.shared.state.marqueeFontMode == .desktop
            ? AppConstants.MainWindow.Layout.marqueeTrueType
            : AppConstants.MainWindow.Layout.marquee
    }
    
    /// Call after title font preferences change.
    public func fontSettingsChanged() {
        frame = MarqueeView.preferredFrame
        cachedWidthKey = nil
        needsDisplay = true
        resetScroll()
    }
    
    /// The chosen TrueType font, shrunk if needed so whole letters (ascender to descender) fit the LCD.
    func trueTypeFont() -> NSFont {
        let state = PersistenceManager.shared.state
        return Self.fittedTitleFont(family: state.desktopFontFamily, size: state.desktopFontSize, height: bounds.height)
    }

    static func fittedTitleFont(family: String, size requestedSize: CGFloat,
                                height: CGFloat = AppConstants.MainWindow.Layout.marqueeTrueType.height) -> NSFont {
        var size = requestedSize
        func make(_ size: CGFloat) -> NSFont {
            NSFont(name: family, size: size) ?? NSFont.systemFont(ofSize: size)
        }
        var font = make(size)
        while font.ascender - font.descender > height - 1, size > 5 {
            size -= 0.5
            font = make(size)
        }
        return font
    }
    
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    /// Shows a temporary status message (e.g. Volume, Balance, EQ, Seek) for `duration` seconds,
    /// then automatically reverts back to displaying the current track title.
    /// A short flash: the default for messages like "Stream Error"
    public static let flashDuration: TimeInterval = 1.5

    public func showTemporaryMessage(_ message: String, duration: TimeInterval = MarqueeView.flashDuration) {
        temporaryMessage = message
        currentDisplayText = message
        resetScroll()
        needsDisplay = true
        
        temporaryTimer?.invalidate()
        temporaryTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.temporaryMessage = nil
            self.temporaryTimer = nil
            self.currentDisplayText = self.text
            self.resetScroll()
            self.needsDisplay = true
        }
    }
    
    public func resetScroll() {
        scrollOffset = 0.0
        pauseTicksRemaining = Int(AppConstants.Marquee.pauseDuration / AppConstants.Marquee.scrollInterval)
        updateScrollTimer()
    }
    
    /// Re-evaluates whether the scroll timer should run (call after text, font or preference changes).
    public func updateScrollTimer() {
        let needsScrolling = isScrollingActive
            && PersistenceManager.shared.state.isMarqueeScrollEnabled
            && currentTextWidth() > bounds.width
        if needsScrolling {
            guard scrollTimer == nil else { return }
            let timer = Timer(timeInterval: AppConstants.Marquee.scrollInterval, repeats: true) { [weak self] _ in
                self?.tick()
            }
            timer.tolerance = 0.01
            RunLoop.main.add(timer, forMode: .common)
            scrollTimer = timer
        } else {
            // A hidden window keeps its place and goes on from there when it is back
            scrollTimer?.invalidate()
            scrollTimer = nil
        }
    }
    
    public var isScrollTimerRunning: Bool { scrollTimer != nil }
    
    /// One scrolling round: the text with the separator after it.
    var loopText: String { currentDisplayText + AppConstants.Marquee.separator }

    /// Pixel width of the current text; measured once per text/font change instead of on every tick.
    private func currentTextWidth() -> CGFloat {
        measure()
        return cachedWidth
    }

    /// Pixel width of `loopText`: the distance the second copy trails the first.
    func loopWidth() -> CGFloat {
        measure()
        return cachedLoopWidth
    }

    private func measure() {
        let state = PersistenceManager.shared.state
        guard state.marqueeFontMode == .desktop else {
            cachedWidthKey = nil
            cachedWidth = CGFloat(currentDisplayText.count) * AppConstants.Font.charWidth
            cachedLoopWidth = CGFloat(loopText.count) * AppConstants.Font.charWidth
            return
        }
        let key = "\(state.desktopFontFamily)|\(state.desktopFontSize)|\(bounds.height)|\(currentDisplayText)"
        if key == cachedWidthKey { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: trueTypeFont()]
        cachedWidth = NSString(string: currentDisplayText).size(withAttributes: attrs).width
        cachedLoopWidth = NSString(string: loopText).size(withAttributes: attrs).width
        cachedWidthKey = key
    }
    
    private func tick() {
        let totalTextWidth = currentTextWidth()
        guard PersistenceManager.shared.state.isMarqueeScrollEnabled, totalTextWidth > bounds.width else {
            // Text now fits (or scrolling was disabled in preferences): stop ticking
            scrollOffset = 0
            needsDisplay = true
            updateScrollTimer()
            return
        }
        
        if pauseTicksRemaining > 0 {
            pauseTicksRemaining -= 1
            return
        }
        
        scrollOffset += 2.0 // Classic Winamp 2px step
        
        if scrollOffset >= loopWidth() {
            scrollOffset = 0.0
            pauseTicksRemaining = Int(AppConstants.Marquee.pauseDuration / AppConstants.Marquee.scrollInterval)
        }
        
        needsDisplay = true
    }
    
    private struct Strip {
        let sheet: CGImage
        let density: Int
        let text: String
        let scale: CGFloat
        let size: CGSize
        let background: CGImage
        let letters: CGImage
    }
    private var strip: Strip?

    /// Keep the space pattern stationary even when a skin uses transparent letters.
    private func drawStrip(_ text: String, width: CGFloat, in context: CGContext) -> Bool {
        let device = context.convertToDeviceSpace(bounds)
        let scale = device.width / bounds.width
        guard scale >= 1, scale == scale.rounded(), context.ctm.b == 0, context.ctm.c == 0, abs(device.height - scale * bounds.height) < 0.001,
              abs(device.minX.rounded() - device.minX) < 0.001, abs(device.minY.rounded() - device.minY) < 0.001,
              (width + bounds.width) * bounds.height * scale * scale * 4 <= 512 * 1024,
              let (sheet, density) = SkinManager.shared.sheetWithScale("TEXT") else { return false }
        if strip?.sheet !== sheet || strip?.density != density || strip?.text != text ||
            strip?.scale != scale || strip?.size != bounds.size {
            func render(_ w: CGFloat, _ draw: (CGContext) -> Void) -> CGImage? {
                guard let bitmap = CGContext(data: nil, width: Int(w * scale), height: Int(bounds.height * scale),
                                             bitsPerComponent: 8, bytesPerRow: 0, space: Skin.colorSpace,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
                bitmap.translateBy(x: 0, y: bounds.height * scale)
                bitmap.scaleBy(x: scale, y: -scale)
                bitmap.interpolationQuality = .none
                draw(bitmap)
                return bitmap.makeImage()
            }
            guard let bg = render(bounds.width, { BitmapFont.drawSpaceBackground(in: $0, width: bounds.width, height: bounds.height) }),
                  let letters = render(width, { BitmapFont.draw(string: text, in: $0, at: .zero) }) else { return false }
            strip = Strip(sheet: sheet, density: density, text: text, scale: scale, size: bounds.size, background: bg, letters: letters)
        }
        guard let strip else { return false }
        context.drawSkinImage(strip.background, in: bounds)
        context.drawSkinImage(strip.letters, in: CGRect(x: -scrollOffset, y: 0, width: width, height: bounds.height))
        if width - scrollOffset < bounds.width {
            context.drawSkinImage(strip.letters, in: CGRect(x: width - scrollOffset, y: 0, width: width, height: bounds.height))
        }
        return true
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .none
        
        // Clip to marquee bounds
        context.clip(to: bounds)
        
        let state = PersistenceManager.shared.state
        // Long text scrolls as "title  ***  title"; text that fits shows alone
        let scrolls = currentTextWidth() > bounds.width
        let shown = scrolls ? loopText : currentDisplayText
        let width = cachedLoopWidth
        if scrolls, state.marqueeFontMode == .bitmap, temporaryMessage == nil,
           drawStrip(shown, width: width, in: context) { return }
        strip = nil
        BitmapFont.drawSpaceBackground(in: context, width: bounds.width, height: bounds.height)
        let loopedX = width - scrollOffset
        
        if state.marqueeFontMode == .desktop {
            let font = trueTypeFont()
            
            // Text color from current skin playlist style, or classic fluorescent green
            let textColor = SkinManager.shared.currentSkin?.playlistStyle.normalColor
                ?? NSColor(red: 0.0, green: 0.9, blue: 0.0, alpha: 1.0)
            
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor
            ]
            let str = NSString(string: shown)
            // Center the glyph box (ascender..descender). draw(at:) positions the whole line box, which
            // includes the font's leading above the baseline, so take that extra space back out.
            let glyphHeight = font.ascender - font.descender
            let lineHeight = str.size(withAttributes: attrs).height
            let yPos = ((bounds.height - glyphHeight) / 2 - (lineHeight - glyphHeight)).rounded()
            
            // Draw primary desktop text
            str.draw(at: CGPoint(x: -scrollOffset, y: yPos), withAttributes: attrs)
            
            // If scrolling, draw trailing looped copy
            if scrollOffset > 0 {
                str.draw(at: CGPoint(x: loopedX, y: yPos), withAttributes: attrs)
            }
        } else {
            // 2. Draw primary text using authentic BitmapFont
            BitmapFont.draw(string: shown, in: context, at: CGPoint(x: -scrollOffset, y: 0))
            
            // 3. If scrolling, loop text
            if scrollOffset > 0 {
                BitmapFont.draw(string: shown, in: context, at: CGPoint(x: loopedX, y: 0))
            }
        }
    }
    
    deinit {
        scrollTimer?.invalidate()
        temporaryTimer?.invalidate()
    }
}
