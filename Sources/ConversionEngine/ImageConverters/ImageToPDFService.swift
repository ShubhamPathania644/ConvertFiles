import Foundation
import ImageIO
import UniformTypeIdentifiers

/// JPG / PNG / HEIC / TIFF → PDF. One page per image (every frame of a
/// multi-page TIFF), either combined into one PDF or one PDF per image.
public struct ImageToPDFService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let o = context.options
        guard (0...144).contains(o.margin) else { throw ConversionError.invalidOption("Choose a margin up to 2 inches.") }
        let name = job.inputs.count == 1 ? "\(job.primary.baseName).pdf" : "Combined Images.pdf"
        let output = context.output(name)
        let estimate = job.inputs.reduce(Int64(0)) { $0 + FileChecks.size(of: $1.url) }
        try FileChecks.requireSpace(estimate, at: context.directory)

        let pdf = try PageRenderer.pdfContext(writingTo: output, info: [kCGPDFContextTitle as String: job.primary.baseName])
        var closed = false
        defer { if !closed { pdf.closePDF() } }
        for (index, input) in job.inputs.enumerated() {
            try Work.checkCancellation()
            let frames = try Self.frameCount(input.url)
            for frame in 0..<frames {
                try autoreleasepool {
                    let image = try Self.loadImage(input.url, frame: frame)
                    let imageSize = CGSize(width: image.width, height: image.height)
                    let pageSize = Self.pageSize(for: imageSize, options: o)
                    let area = CGRect(origin: .zero, size: pageSize).insetBy(dx: o.margin, dy: o.margin)
                    PageRenderer.beginPage(pdf, size: pageSize)
                    pdf.saveGState()
                    pdf.clip(to: area)
                    pdf.interpolationQuality = .high
                    pdf.draw(image, in: Self.placement(imageSize, in: area, scaling: o.pageSize == .fitImage ? .fit : o.scaling))
                    pdf.restoreGState()
                    pdf.endPDFPage()
                }
            }
            context.progress(Double(index + 1) / Double(job.inputs.count))
        }
        pdf.closePDF()
        closed = true
        try PDFVerifier.verify(output)
        return ConversionOutput(files: [output])
    }

    static func pageSize(for image: CGSize, options o: ConversionOptions) -> CGSize {
        guard let portrait = o.pageSize.portraitSize else {
            // Image pixels as points (72 DPI), capped at 200 inches, plus margins.
            let scale = min(1, 14_400 / max(image.width, image.height))
            return CGSize(width: (image.width * scale).rounded() + 2 * o.margin,
                          height: (image.height * scale).rounded() + 2 * o.margin)
        }
        let landscape: Bool
        switch o.orientation {
        case .automatic: landscape = image.width > image.height
        case .portrait: landscape = false
        case .landscape: landscape = true
        }
        return landscape ? CGSize(width: portrait.height, height: portrait.width) : portrait
    }

    static func placement(_ size: CGSize, in rect: CGRect, scaling: ImageScaling) -> CGRect {
        let fit = min(rect.width / size.width, rect.height / size.height)
        let scale: CGFloat
        switch scaling {
        case .fit: scale = fit
        case .fill: scale = max(rect.width / size.width, rect.height / size.height)
        case .original: scale = min(1, fit)
        }
        let w = size.width * scale, h = size.height * scale
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    static func frameCount(_ url: URL) throws -> Int {
        try FileChecks.requireReadableFile(url)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw ConversionError.unsupportedFormat(url.lastPathComponent)
        }
        return CGImageSourceGetCount(source)
    }

    /// Loads one frame with EXIF orientation applied. Unrotated JPEGs pass through
    /// untouched (no re-compression); lossless formats stay lossless; HEIC becomes high-quality JPEG.
    static func loadImage(_ url: URL, frame: Int) throws -> CGImage {
        let name = url.lastPathComponent
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let typeID = CGImageSourceGetType(source) as String?, let type = UTType(typeID) else {
            throw ConversionError.unsupportedFormat(name)
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, frame, nil) as? [CFString: Any] ?? [:]
        let orientation = properties[kCGImagePropertyOrientation] as? UInt32 ?? 1
        if type.conforms(to: .jpeg), orientation == 1, let image = CGImageSourceCreateImageAtIndex(source, frame, nil) {
            return image
        }
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height, 1),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let oriented = CGImageSourceCreateThumbnailAtIndex(source, frame, options as CFDictionary) else {
            throw ConversionError.unsupportedFormat(name)
        }
        let lossless = type.conforms(to: .png) || type.conforms(to: .tiff) || type.conforms(to: .gif) || type.conforms(to: .bmp)
        return lossless ? oriented : try ImageEncoding.jpegImage(from: oriented, quality: 0.92)
    }
}
