import AppKit

/// The single source of the app icon. Used for the .icns (Scripts/make_icon.swift),
/// the Dock icon at runtime, and the logo inside the app, so they always match.
/// AppKit only, so the icon script can compile it on its own.
enum AppIconArtwork {
    static let gradientStart = NSColor(red: 0.98, green: 0.50, blue: 0.30, alpha: 1)
    static let gradientEnd = NSColor(red: 0.91, green: 0.27, blue: 0.24, alpha: 1)

    /// Draws the icon into `bounds`. `insetFraction` is the transparent margin macOS
    /// icons use on the Dock grid (0.1); in-app logos use 0 so they fill their frame.
    static func draw(in bounds: NSRect, insetFraction: CGFloat = 0.1) {
        let inset = bounds.width * insetFraction
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let shape = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
        NSGradient(starting: gradientStart, ending: gradientEnd)?.draw(in: shape, angle: -60)
        // A white page with the brand-coloured two-way arrow: "convert this file".
        drawSymbol("doc.fill", color: .white, pointSize: rect.width * 0.58, weight: .regular,
                   center: NSPoint(x: rect.midX, y: rect.midY), shadow: true)
        drawSymbol("arrow.left.arrow.right", color: gradientEnd, pointSize: rect.width * 0.23, weight: .heavy,
                   center: NSPoint(x: rect.midX, y: rect.midY - rect.height * 0.05), shadow: false)
    }

    private static func drawSymbol(_ name: String, color: NSColor, pointSize: CGFloat, weight: NSFont.Weight,
                                   center: NSPoint, shadow: Bool) {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            .applying(.init(paletteColors: [color]))
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        NSGraphicsContext.saveGraphicsState()
        if shadow {
            let s = NSShadow()
            s.shadowColor = NSColor.black.withAlphaComponent(0.18)
            s.shadowBlurRadius = pointSize * 0.06
            s.shadowOffset = NSSize(width: 0, height: -pointSize * 0.03)
            s.set()
        }
        let size = symbol.size
        symbol.draw(in: NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                               width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Resolution-independent image (redrawn at whatever size and scale it's shown).
    static func image(side: CGFloat, insetFraction: CGFloat = 0.1) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            draw(in: rect, insetFraction: insetFraction)
            return true
        }
    }

    /// PNG at an exact pixel size, for the .iconset.
    static func png(pixels: Int) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
