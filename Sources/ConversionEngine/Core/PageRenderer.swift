import Foundation
import PDFKit
import CoreGraphics

/// Low-level page drawing shared by rasterizing and re-drawing services.
enum PageRenderer {
    /// The visible page size in points, accounting for the page's rotation.
    static func displaySize(of page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox)
        let rotated = abs(page.rotation) % 180 == 90
        return rotated ? CGSize(width: box.height, height: box.width) : box.size
    }

    /// Draws `page` so that its visible area fills (0, 0, displaySize) in `context`.
    /// PDFKit applies the page rotation and crop-box offset for us.
    static func draw(_ page: PDFPage, in context: CGContext) {
        context.saveGState()
        page.draw(with: .cropBox, to: context)
        context.restoreGState()
    }

    /// Rasterizes a page at `dpi`. The background is white (PDF pages have no
    /// inherent background colour and would otherwise be transparent).
    static func image(of page: PDFPage, dpi: CGFloat, pageNumber: Int) throws -> CGImage {
        let size = displaySize(of: page)
        let scale = dpi / 72
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard width > 0, height > 0 else { throw ConversionError.renderFailed(page: pageNumber) }
        // 16k px per side / ~250 MP keeps memory under ~1 GB per page.
        guard width <= 16_384, height <= 16_384, width * height <= 250_000_000 else {
            throw ConversionError.imageTooLarge
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw ConversionError.renderFailed(page: pageNumber)
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        draw(page, in: context)
        guard let image = context.makeImage() else { throw ConversionError.renderFailed(page: pageNumber) }
        return image
    }

    /// Opens a Core Graphics PDF context writing to `url`.
    static func pdfContext(writingTo url: URL, info: [String: Any]? = nil) throws -> CGContext {
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: nil, info as CFDictionary?) else {
            throw ConversionError.writeFailed(url.lastPathComponent)
        }
        return context
    }

    static func beginPage(_ context: CGContext, size: CGSize) {
        var box = CGRect(origin: .zero, size: size)
        let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size) as CFData
        context.beginPDFPage([kCGPDFContextMediaBox as String: boxData] as CFDictionary)
    }
}
